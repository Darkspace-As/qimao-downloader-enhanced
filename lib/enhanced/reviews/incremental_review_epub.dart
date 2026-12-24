// Local incremental merge: one bounded XHTML tree and one SQLite page at a time.
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import '../download/file_digest.dart';
import '../download/book_review_images.dart';
import '../download/publication_progress.dart';
import '../download/review_marker_audit.dart';
import '../download/review_photo_binding.dart';
import 'dart:isolate';
import 'incremental_pages.dart';
import 'package:xml/xml.dart';
import '../download/epub_review_recovery.dart';
import '../download/epub_source_snapshot.dart';
import 'bounded_epub_zip.dart';
import 'long_review_store.dart';
import 'incremental_review_audit.dart';
import 'review.dart';
import 'review_stage.dart';
import 'review_epub_exporter.dart' show ReviewEpubExporter;
import 'streaming_epub_zip.dart';

class IncrementalEpubReport {
  const IncrementalEpubReport(this.original,this.added,this.duplicates,this.unlocated,this.outside,this.bytes,{this.conflicts=0,this.verified=const {}});
  final int original,added,duplicates,unlocated,outside,bytes;
  final int conflicts;
  final Map<String,int> verified;
  Map<String,int> get metrics => {
    ...verified, 'rc17OriginalRows': original, 'rc17AddedRows': added, 'rc17Duplicates': duplicates,
    'rc17Unlocated': unlocated, 'rc17Outside': outside, 'rc17Conflicts': conflicts,
  };
  bool get allCovered=>unlocated==0&&outside==0&&conflicts==0;
}

class IncrementalReviewEpub {
  static const maxChapterXml=32*1024*1024;
  static const maxChapterRows=50000;
  static const maxAddedImageBytes=20*1024*1024;
  static const _lineage='META-INF/maofan-rc17.json';
  static Future<void> purgeStaging(Directory parent,{DateTime? now}) async {
    if(!await parent.exists())return;
    final cutoff=(now??DateTime.now()).subtract(const Duration(hours:24));
    await for(final entry in parent.list(followLinks:false)){
      if(entry is! Directory)continue;
      final name=entry.uri.pathSegments.where((v)=>v.isNotEmpty).last;
      if((name.startsWith('.rc17-merge-')||name.startsWith('.rc17-online-'))&&
        (await entry.stat()).modified.isBefore(cutoff)){
        await cleanReviewStage(entry);
      }
    }
  }
  static XmlElement _el(String name,[Map<String,String> attrs=const {},List<XmlNode> nodes=const []])=>
    XmlElement(XmlName.fromString(name),[for(final e in attrs.entries)XmlAttribute(XmlName.fromString(e.key),e.value)],nodes);
  static bool _css(XmlElement e,String value)=>(e.getAttribute('class')??'').split(' ').contains(value);
  static XmlElement _first(XmlNode node,String name)=>node.descendants.whereType<XmlElement>().firstWhere((e)=>e.name.local==name);
  static Future<String> _digest(File f)=>fileDigest(f.path);
  static bool _validXml(String s)=>s.runes.every((c)=>c==9||c==10||c==13||
    (c>=32&&c<=0xd7ff)||(c>=0xe000&&c<=0xfffd)||(c>=0x10000&&c<=0x10ffff));
  static String imageIdentity(Review r)=>_identity(r);
  static String _identity(Review r)=>sha256.convert(utf8.encode(EpubReviewRecovery.identity(r))).toString();
  static Stream<Review> _rows(IncrementalPages pages,String chapter) async* {
    var cursor=0;
    while(true){
      final rows=await pages.fetch(chapter,cursor);
      if(rows.isEmpty)return;
      for(final raw in rows){
        cursor=raw['seq'] as int;
        final data=jsonDecode(raw['payload'] as String) as Map<String,dynamic>;
        if(raw['anchor_payload']!=null)data['anchor']=jsonDecode(raw['anchor_payload'] as String);
        yield Review.fromJson(data);
      }
    }
  }
  static XmlElement _article(Review r,String id)=>_el('article',{'id':id,'class':'review',
    'data-maofan-review':base64Encode(utf8.encode(jsonEncode(r.toJson())))},[
      if(r.nickname!=null)_el('p',{'class':'review-meta no-indent'},[XmlText('昵称：${r.nickname}')]),
      if(r.likes!=null)_el('p',{'class':'review-meta no-indent'},[XmlText('点赞：${r.likes}')]),
      if(r.body!=null)_el('p',{},[XmlText(r.body!)]),
      if(r.isRatingOnly)_el('p',{'class':'no-indent'},[XmlText('仅评分 · ${r.evaluationLabel}（无文字正文）')])
      else if(r.rating!=null)_el('p',{},[XmlText('评分：${r.rating}')]),
      if(r.time!=null)_el('p',{},[XmlText('时间：${r.time}')]),
    ]);
  static String _plain(XmlElement p)=>p.children.where((n)=>n is! XmlElement||!_css(n,'review-reference'))
    .map((n)=>n is XmlText?n.value:n is XmlElement?n.innerText:'').join();

  static Future<BoundedEpubZip> validateSource(EpubSnapshotReader baseline,File source) async {
    final zip=await BoundedEpubZip.open(source);
    return _validate(baseline,zip,await _digest(source));
  }

  static Future<BoundedEpubZip> _validate(EpubSnapshotReader baseline,BoundedEpubZip zip,String digest) async {
    if(digest!=baseline.epubDigest){
      final lineage=jsonDecode(utf8.decode(await zip.bytes(zip.require(_lineage),limit:4096))) as Map;
      if(lineage['version']!=1||lineage['baseline']!=baseline.epubDigest||lineage['book']!=baseline.book.bookId){
        throw StateError('增量副本与原正文快照不对应');
      }
    }
    final opf=XmlDocument.parse(utf8.decode(await zip.bytes(zip.require('EPUB/package.opf'),limit:4*1024*1024)));
    if(opf.rootElement.getAttribute('unique-identifier')!='book-id' ||
      !opf.descendants.whereType<XmlElement>().any((e)=>e.name.local=='identifier'&&e.getAttribute('id')=='book-id'&&e.innerText==baseline.book.bookId)){
      throw StateError('EPUB 书籍身份不一致');
    }
    return zip;
  }

  /// A bounded optimization only: an oversized scope falls back to no skip
  /// hints; the actual merge still checks existing identities chapter by chapter.
  static Future<List<Review>> existingScope(EpubSnapshotReader baseline,File source,int first,int last) =>
      Isolate.run(() => _scope(baseline,source,first,last), debugName:'maofan-review-scope');

  static Future<List<Review>> _scope(EpubSnapshotReader baseline,File source,int first,int last) async {
    if(first<1||last<first||last>baseline.book.catalog.length||last-first+1>100)throw RangeError('Invalid range');
    final zip=await validateSource(baseline,source);
    final rows=<Review>[];
    var units=0;
    for(var i=first;i<=last;i++){
      final chapter=baseline.book.catalog[i-1];
      final doc=XmlDocument.parse(utf8.decode(await zip.bytes(zip.require('EPUB/text/chapter-$i.xhtml'),limit:maxChapterXml)));
      for(final e in doc.descendants.whereType<XmlElement>().where((e)=>e.name.local=='article'&&_css(e,'review'))){
        final encoded=e.getAttribute('data-maofan-review');
        if(encoded==null)return const [];
        units+=encoded.length;
        if(units>16*1024*1024||rows.length>=10000)return const [];
        final row=Review.fromJson(jsonDecode(utf8.decode(base64Decode(encoded))) as Map<String,dynamic>);
        if(row.bookId!=baseline.book.bookId||row.chapterId!=chapter.id||row.type!=ReviewType.paragraph||row.anchor==null)throw StateError('原评论身份异常');
        rows.add(row);
      }
    }
    return List.unmodifiable(rows);
  }

  /// Keep the original snapshot for all subsequent copies, without duplicating body files.
  static Future<IncrementalEpubReport> merge(LongReviewStore store,EpubSnapshotReader baseline,
      File source,File target,{void Function(String)? onProgress,bool Function()? cancelled,
        Future<void> Function(IncrementalEpubReport report, String digest)? beforeCommit,
        File? imageFile, Map<String,List<List<int>>> imageAttachments=const {}}) async {
    if (imageFile != null && imageAttachments.isNotEmpty) {
      throw ArgumentError('只能选择一种图片输入');
    }
    void check(){if(cancelled?.call()==true)throw StateError('合并已取消，原文件与临时评论保留');}
    if(await FileSystemEntity.type(target.path,followLinks:false)!=FileSystemEntityType.notFound){
      throw StateError('输出文件已存在');
    }
    check();
    final pending=await target.parent.createTemp('.rc17-merge-');
    final output=File('${pending.path}/book.epub');
    try{
      final (report,outputDigest,digest)=await IncrementalPages.run(
        store,baseline.book.bookId,_job(baseline,source,output,imageAttachments,imageFile),
        onProgress:onProgress,cancelled:cancelled);
      final bytes=report.bytes;
      Future<void> verifyCopy(File file) async {
        if(await FileSystemEntity.type(file.path,followLinks:false)!=FileSystemEntityType.file ||
            await file.length()!=bytes || await _digest(file)!=outputDigest){
          throw StateError('增量副本校验失败，保留原书和临时评论');
        }
      }
      check();
      if(beforeCommit!=null){
        await beforeCommit(report,outputDigest);
        await verifyCopy(output);
        if(await _digest(source)!=digest)throw StateError('原 EPUB 在保存期间发生变化');
      }
      check();
      if(await FileSystemEntity.type(target.path,followLinks:false)!=FileSystemEntityType.notFound){
        throw StateError('目标已存在，原文件保留');
      }
      await output.rename(target.path);
      await verifyCopy(target);
      return report;
    }finally{
      await cleanReviewStage(pending);
    }
  }

  // Decode each data field as soon as the chunked JSON parser finishes it.
  // Only the worker holds the resulting pixels, never a second UI-side map.
  static Future<Map<String,List<List<int>>>> _readImages(
      File file, String bookId, IncrementalPages pages) async {
    const fileLimit = 28 * 1024 * 1024;
    if (await file.length() > fileLimit) throw StateError('图片资料超过28MiB');
    var size = 0, received = 0;
    final decoder = JsonDecoder((key, value) {
      if (key != 'data' || value is! String) return value;
      if (value.length > ((BookReviewImages.maxImageBytes + 2) ~/ 3) * 4) {
        throw StateError('图片资料超限');
      }
      final bytes = base64Decode(value);
      size += bytes.length;
      if (size > maxAddedImageBytes || bytes.length > BookReviewImages.maxImageBytes) {
        throw StateError('图片资料超限');
      }
      if (!BookReviewImages.supportedBytes(bytes)) throw const FormatException();
      return bytes;
    });
    try {
      final value = await file.openRead().map((chunk) {
        pages.check();
        received += chunk.length;
        if (received > fileLimit) throw StateError('图片资料超过28MiB');
        return chunk;
      }).transform(utf8.decoder).transform(decoder).single;
      if (value is! Map || value['version'] != 1 || value['images'] is! List) {
        throw const FormatException();
      }
      final result = <String,List<List<int>>>{};
      for (final item in value['images'] as List) {
        if (item is! Map || item['review'] is! Map<String,dynamic> ||
            item['data'] is! List<int>) {
          throw const FormatException();
        }
        final row = Review.fromJson(item['review'] as Map<String,dynamic>);
        if (row.bookId != bookId) throw StateError('图片书籍身份不一致');
        final group = result.putIfAbsent(imageIdentity(row), () => []);
        if (group.length >= 20) throw StateError('单条图片数量超过20');
        group.add(item['data'] as List<int>);
      }
      return result;
    } on FormatException {
      throw StateError('图片资料格式不正确');
    } on TypeError {
      throw StateError('图片资料格式不正确');
    }
  }

  // Created outside merge() so no database, history or UI callback can be
  // captured in the worker closure. Rename stays on the transaction owner.
  static Future<(IncrementalEpubReport,String,String)> Function(IncrementalPages) _job(
    EpubSnapshotReader baseline,File source,File output,Map<String,List<List<int>>> supplied, File? imageFile,
  ) => (pages) async {
    final check=pages.check;
    if (imageFile != null) pages.progress('正在读取并核验本地评论配图');
    final imageAttachments = imageFile == null ? supplied :
        await _readImages(imageFile, baseline.book.bookId, pages);
    check();
    final zip=await BoundedEpubZip.open(source);
    final digest=fileDigestSync(source.path);
    await _validate(baseline,zip,digest);
    final names=zip.entries.map((e)=>e.name).toSet();
    final book=baseline.book;
    final opf=XmlDocument.parse(utf8.decode(await zip.bytes(zip.require('EPUB/package.opf'),limit:4*1024*1024)));
    final chapterPaths={for(var i=0;i<book.catalog.length;i++)'EPUB/text/chapter-${i+1}.xhtml':i};
    if(!names.containsAll(chapterPaths.keys)||
        names.where((n)=>RegExp(r'^EPUB/text/chapter-\d+\.xhtml$').hasMatch(n)).length!=chapterPaths.length){
      throw StateError('EPUB 章节目录不一致');
    }
    // Validate identities and capacities before creating the pending file.
    var original=0,added=0,duplicates=0,unlocated=0,processed=0,conflicts=0;
    final changed=<String>{_lineage};
    final addedAssets=<String,List<int>>{};
    final consumedImages=<String>{};
    var assetBytes=0;
    // Older app-generated files may contain invalid empty optional metadata.
    // Preserve nonempty values and never remove an identified/refinable element.
    final metadata = _first(opf, 'metadata');
    final emptyOptional = metadata.childElements.where((e) =>
      e.namespaceUri == 'http://purl.org/dc/elements/1.1/' &&
      (e.name.local == 'description' || e.name.local == 'rights') &&
      e.getAttribute('id') == null && e.innerText.trim().isEmpty).toList();
    for (final element in emptyOptional) {
      element.remove();
    }
    var opfChanged=emptyOptional.isNotEmpty;
    final manifest=_first(opf,'manifest');
    final manifestIds=manifest.childElements.map((e)=>e.getAttribute('id')).toSet();
    final expectedXmlHashes=<String,String>{};
    // One new asset per count. A shared marker must never be overwritten.
    final markerColors = <String,String>{};
    Future<void> updateBubble(XmlElement image, int count) async {
      final src = image.getAttribute('src') ?? '';
      if (!RegExp(r'^\.\./images/comment-marker-\d+\.svg$').hasMatch(src)) {
        throw StateError('原段评气泡资源无法识别');
      }
      final original = 'EPUB/${src.substring(3)}';
      if (!markerColors.containsKey(original)) {
        final svg = XmlDocument.parse(utf8.decode(await zip.bytes(zip.require(original),limit:16384)));
        final color = svg.findAllElements('path').firstOrNull?.getAttribute('stroke');
        if (color == null || !RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(color)) {
          throw StateError('原段评气泡颜色无效');
        }
        markerColors[original] = color;
      }
      final href = 'images/comment-marker-$count.svg';
      final path = 'EPUB/$href';
      if (!names.contains(path) && !addedAssets.containsKey(path)) {
        final id = 'rc17-marker-$count';
        if (!manifestIds.add(id)) throw StateError('气泡清单身份冲突');
        addedAssets[path] = utf8.encode(ReviewEpubExporter.bubbleSvg(count,color:markerColors[original]!));
        manifest.children.add(_el('item',{'id':id,'href':href,'media-type':'image/svg+xml'}));
        opfChanged = true;
      }
      image.setAttribute('src','../$href');
      image.setAttribute('alt','段评 $count 条');
    }
    final reusedImages=<String>{};
    var inputImageBytes=0;
    final checkedDigests=<String>{};
    for(final images in imageAttachments.values){
      check();
      if(images.isEmpty||images.length>20)throw StateError('每条评论需提供 1 到 20 张图片');
      for(final bytes in images){
        inputImageBytes+=bytes.length;
        if(inputImageBytes>maxAddedImageBytes||bytes.length>5*1024*1024)throw StateError('图片输入超限');
        final hash=sha256.convert(bytes).toString();
        if(!checkedDigests.add(hash))continue;
        for(final ext in ['png','jpg']){
          final path='EPUB/images/rc18-$hash.$ext';
          if(!names.contains(path))continue;
          if((await sha256.bind(zip.read(zip.require(path))).first).toString()!=hash||
            !manifest.childElements.any((e)=>e.getAttribute('href')=='images/rc18-$hash.$ext')) {
            throw StateError('已有图片资源校验失败');
          }
          reusedImages.add(path);
        }
      }
    }
    final all=pages.count;
    Future<void> writeBook() async {
        final out=await output.open(mode:FileMode.write);
        try{
          final writer=StreamingEpubZip(out);
          XmlDocument? newBookDoc,nav;
          XmlElement makeArticle(Review row,String id,String chapterId){
            final article=_article(row,id),key=_identity(row);
            final images=imageAttachments[key];
            if(images==null)return article;
            if(images.length>20)throw StateError('单条图片数量超过20');
            for(final bytes in images){
              const pngMagic=[137,80,78,71,13,10,26,10];
              final png=bytes.length>=pngMagic.length&&List.generate(pngMagic.length,(i)=>bytes[i]==pngMagic[i]).every((v)=>v);
              final jpeg=bytes.length>=4&&bytes[0]==255&&bytes[1]==216&&bytes[2]==255&&bytes[bytes.length-2]==255&&bytes.last==217;
              if((!png&&!jpeg)||bytes.length>5*1024*1024)throw StateError('评论图片格式或容量不支持');
              final digest=sha256.convert(bytes).toString();
              final name='rc18-$digest${png?'.png':'.jpg'}',path='EPUB/images/$name';
              if(!addedAssets.containsKey(path)&&!reusedImages.contains(path)){
                if(names.contains(path))throw StateError('图片资源名称与原文件冲突');
                assetBytes+=bytes.length;
                if(assetBytes>maxAddedImageBytes)throw StateError('本轮图片超过20MiB');
                final itemId='rc18-image-$digest';
                if(!manifestIds.add(itemId))throw StateError('图片清单身份冲突');
                addedAssets[path]=bytes;
                manifest.children.add(_el('item',{'id':itemId,'href':'images/$name','media-type':png?'image/png':'image/jpeg'}));
                opfChanged=true;
              }
              article.children.add(_el('p',{'class':'no-indent review-image'},[_el('img',{
                'src':(chapterId.isEmpty?'images/':'../images/')+name,'alt':'评论图片',
                ReviewPhotoBinding.digestKey:digest})]));
            }
            ReviewPhotoBinding.bind(article);
            consumedImages.add(key);
            return article;
          }
          Future<bool> append(XmlDocument doc,String chapterId,{List<XmlElement>? paragraphs}) async {
            final old=<String,String>{},ids=<String>{};
            final priorImages=<String,List<String>>{};
            var legacy=false,oldCount=0;
            for(final e in doc.descendants.whereType<XmlElement>()){
              final id=e.getAttribute('id');
              if(id!=null&&!ids.add(id))throw StateError('原 XHTML 含重复锚点');
              if(e.name.local!='article'||!_css(e,'review'))continue;
              original++;oldCount++;
              final encoded=e.getAttribute('data-maofan-review');
              if(encoded==null){legacy=true;continue;}
              if(encoded.length>512*1024)throw StateError('原评论恢复记录超限');
              final r=Review.fromJson(jsonDecode(utf8.decode(base64Decode(encoded))) as Map<String,dynamic>);
              if(r.bookId!=book.bookId||(r.chapterId??'')!=chapterId||
                (chapterId.isEmpty?r.type!=ReviewType.book:r.type!=ReviewType.paragraph||r.anchor==null)||
                old.containsKey(_identity(r))) {
                throw StateError('原评论身份异常或重复');
              }
              final key=_identity(r);
              old[key]=sha256.convert(utf8.encode(jsonEncode(r.toJson()))).toString();
              if(imageAttachments.containsKey(key)){
                final prefix=chapterId.isEmpty?'':'../';
                final paths=<String>[];
                for(final image in e.findAllElements('img')){
                  final src=image.getAttribute('src')??'';
                  if(!src.startsWith('${prefix}images/'))throw StateError('原评论图片路径无效');
                  paths.add('EPUB/${src.substring(prefix.length)}');
                }
                priorImages[key]=paths;
              }
            }
            if(oldCount>maxChapterRows)throw StateError('单章原评论数量超限');
            var serial=0;
            String fresh(String prefix){
              String id;
              do{id='rc17-$prefix-${++serial}';}while(!ids.add(id));
              return id;
            }
            final ps=paragraphs??const <XmlElement>[];
            final texts=ReviewAnchorIndex(ps.map(_plain));
            final elements={for(final e in doc.descendants.whereType<XmlElement>())
              if(e.getAttribute('id')!=null)e.getAttribute('id')!:e};
            final touched=<XmlElement,XmlElement>{};
            final locations=<String,int?>{};
            final originalArticles=doc.descendants.whereType<XmlElement>().where((e)=>e.name.local=='article'&&_css(e,'review')).toList();
            final originalHashes=originalArticles.map((e)=>sha256.convert(utf8.encode(e.toXmlString())).toString()).toList();
            final section=paragraphs==null?null:ps.isEmpty?_first(doc,'section'):ps.first.parent as XmlElement;
            XmlElement? appendix=section?.childElements.where((e)=>_css(e,'chapter-reviews')).firstOrNull;
            var modified=false;
            await for(final row in _rows(pages,chapterId)){
              check();processed++;
              if(legacy || !row.hasExportableContent){unlocated++;continue;}
              if(![row.body,row.nickname,row.id,row.source,row.bookId,row.chapterId,row.parentId,row.anchor?.text,row.anchor?.previousText,row.anchor?.nextText].whereType<String>().every(_validXml)){unlocated++;continue;}
              final key=_identity(row);
              final payload=sha256.convert(utf8.encode(jsonEncode(row.toJson()))).toString();
              if(old.containsKey(key)){
                // A retried batch may include photos that were already committed.
                // Match every image in order, keeping the original node untouched.
                var matches=old[key]==payload;
                final requested=imageAttachments[key];
                if(requested!=null){
                  final existing=priorImages[key];
                  if(existing!=null){
                    consumedImages.add(key);
                    matches=matches && existing.length==requested.length;
                    for(var i=0;matches&&i<existing.length;i++){
                      check();
                      final file=zip.require(existing[i]);
                      matches=file.size==requested[i].length &&
                          await sha256.bind(zip.read(file)).first==sha256.convert(requested[i]);
                    }
                  }
                }
                if(matches){duplicates++;}else{conflicts++;}
                continue;
              }
              if(chapterId.isEmpty){
                if(row.type!=ReviewType.book){unlocated++;continue;}
                _first(doc,'body').children.add(makeArticle(row,fresh('note'),chapterId));
              }else{
                if(row.type!=ReviewType.paragraph||row.anchor==null){unlocated++;continue;}
                final anchor=row.anchor!;
                final key=sha256.convert(utf8.encode(jsonEncode(anchor.toJson()))).toString();
                final index=locations.putIfAbsent(key,()=>anchor.locate(texts).index);
                if(index==null){
                  unlocated++;continue;
                }
                final para=ps[index];
                var ref=para.childElements.where((e)=>_css(e,'review-reference')).firstOrNull;
                XmlElement? group;
                if(ref!=null){
                  final href=ref.getAttribute('href');
                  if(href==null||!href.startsWith('#'))throw StateError('原段评入口无效');
                  group=elements[href.substring(1)];
                  if(group==null||!_css(group,'review-footnote'))throw StateError('原段评目标缺失');
                  if(!touched.containsKey(group)){
                    ReviewMarkerAudit().reference(ref);
                    ReviewMarkerAudit.group(group,ref);
                  }
                  final refId=ref.getAttribute('id');
                  if(refId==null||!group.childElements.any((e)=>_css(e,'review-backlink')&&e.getAttribute('href')=='#$refId')){
                    throw StateError('原段评返回链接不完整');
                  }
                }else{
                  doc.rootElement.setAttribute('xmlns:epub','http://www.idpf.org/2007/ops');
                  final head=_first(doc,'head');
                  if(!head.childElements.any((e)=>e.name.local=='style'&&e.innerText.contains('.review-footnote'))){
                    head.children.add(_el('style',{'type':'text/css'},[XmlText('.chapter-reviews{border-top:1px solid;margin-top:2em}.review-footnote{margin:1em 0}.review-reference{white-space:nowrap;text-decoration:none}.review-image img{max-width:100%;height:auto}.review-meta{font-size:.9em}.review-backlink{text-indent:0}') ]));
                  }
                  final groupId=fresh('group'),refId=fresh('ref'),headingId=fresh('heading');
                  ref=_el('a',{'id':refId,'href':'#$groupId','class':'review-reference','epub:type':'noteref','role':'doc-noteref'});
                  para.children.add(ref);
                  group=_el('aside',{'id':groupId,'class':'review-footnote','epub:type':'footnote','role':'doc-footnote','aria-labelledby':headingId},[
                    _el('h3',{'id':headingId}),
                    _el('a',{'href':'#$refId','class':'review-backlink'},[XmlText('返回段评入口')]),
                  ]);
                  elements[groupId]=group;
                  if(appendix==null){appendix=_el('section',{'class':'chapter-reviews'},[_el('h2',{},[XmlText('本章评论')])]);section!.children.add(appendix);}
                  appendix.children.add(group);
                }
                group.children.add(makeArticle(row,fresh('note'),chapterId));
                touched[group]=ref;
              }
              old[key]=payload;added++;oldCount++;modified=true;
              if(oldCount>maxChapterRows)throw StateError('单章评论超过50000条，请分卷处理');
            }
            for(final e in touched.entries){
              final count=e.key.childElements.where((n)=>n.name.local=='article'&&_css(n,'review')).length;
              final badge=e.value.childElements.where((n)=>n.name.local=='sup'||n.name.local=='sub').firstOrNull;
              final bubble=e.value.childElements.where((n)=>n.name.local=='img').firstOrNull;
              if(badge!=null){badge.children.clear();badge.children.add(XmlText('$count'));}
              else if(bubble!=null){await updateBubble(bubble,count);}
              else{
                final numeric=RegExp(r'^\s*\[\d+\]$').hasMatch(e.value.innerText);
                e.value.children.clear();
                e.value.children.add(XmlText(numeric?' [$count]':' [段评 $count]'));
              }
              e.value.setAttribute('aria-label','查看本段已收录的 $count 条段评');
              final h=e.key.childElements.where((n)=>n.name.local=='h3').firstOrNull;
              if(h!=null){
                final prior=RegExp(r'（(?:上次)?来源 (\d+) 条；已导出').firstMatch(h.innerText);
                final label=prior!=null?'上次来源 ${prior[1]} 条；已导出 $count 条':
                    h.innerText.contains('来源总数未知')?'已导出 $count 条；来源总数未知':'$count 条';
                h.children.clear();h.children.add(XmlText('本段评论（$label）'));
              }
            }
            for(var i=0;i<originalArticles.length;i++){
              if(originalHashes[i]!=sha256.convert(utf8.encode(originalArticles[i].toXmlString())).toString())throw StateError('原评论节点被改动');
            }
            if(doc.descendants.whereType<XmlElement>().where((e)=>e.name.local=='article'&&_css(e,'review')).length!=oldCount)throw StateError('实际评论节点计数异常');
            return modified;
          }
          if(!names.contains('EPUB/reviews.xhtml')){
            final doc=XmlDocument.parse('<?xml version="1.0" encoding="UTF-8"?><html xmlns="http://www.w3.org/1999/xhtml" xml:lang="zh-CN"><head><title>书评</title><link rel="stylesheet" href="styles/book.css" type="text/css"/></head><body><h1>书评</h1></body></html>');
            if(await append(doc,'')){
              newBookDoc=doc;opfChanged=true;changed.add('EPUB/reviews.xhtml');changed.add('EPUB/nav.xhtml');
              _first(opf,'manifest').children.add(_el('item',{'id':'rc17-book-reviews','href':'reviews.xhtml','media-type':'application/xhtml+xml'}));
              final spine=_first(opf,'spine');
              final first=spine.childElements.firstWhere((e)=>e.getAttribute('idref')?.startsWith('chapter-')==true);
              spine.children.insert(spine.children.indexOf(first),_el('itemref',{'idref':'rc17-book-reviews'}));
              nav=XmlDocument.parse(utf8.decode(await zip.bytes(zip.require('EPUB/nav.xhtml'),limit:4*1024*1024)));
              final list=_first(nav,'ol');
              final firstChapter=list.childElements.firstWhere((e)=>e.descendants.whereType<XmlElement>().any((a)=>a.getAttribute('href')?.startsWith('text/chapter-')==true));
              list.children.insert(list.children.indexOf(firstChapter),_el('li',{},[_el('a',{'href':'reviews.xhtml'},[XmlText('书评')])]));
            }
          }
          Future<void> xml(String name,XmlDocument doc) async {
            final bytes=utf8.encode(doc.toXmlString());
            if(bytes.length>maxChapterXml)throw StateError('修改后 XHTML 超过32 MiB，请分卷处理');
            expectedXmlHashes[name]=sha256.convert(bytes).toString();
            await writer.document(name,bytes);
          }
          var completedChapters = 0;
          for(final entry in zip.entries){
            check();
            final index=chapterPaths[entry.name];
            if(index!=null){
              final bytes=await zip.bytes(entry,limit:maxChapterXml);
              final doc=XmlDocument.parse(utf8.decode(bytes));
              final section=doc.descendants.whereType<XmlElement>().firstWhere((e)=>e.name.local=='section'&&_css(e,'chapter'));
              final ps=section.childElements.where((e)=>e.name.local=='p'&&e.getAttribute('class')==null).toList();
              final snapshot=await baseline.readRange(index+1,index+1);
              final text=snapshot.chapters[book.catalog[index].id]!;
              final expected=text.replaceAll('\r\n','\n').replaceAll('\r','\n').split('\n');
              if(ps.length!=expected.length||List.generate(ps.length,(i)=>_plain(ps[i])!=expected[i]).any((v)=>v)){
                throw StateError('章节正文与原快照不一致');
              }
              if(await append(doc,book.catalog[index].id,paragraphs:ps)){changed.add(entry.name);await xml(entry.name,doc);}
              else{await writer.document(entry.name,bytes);}
              const phase = PublicationProgress.merge;
              completedChapters++;
              if (phase.shouldReport(completedChapters, chapterPaths.length)) {
                pages.progress(phase.message(completedChapters, chapterPaths.length));
              }
            }else if(entry.name=='EPUB/reviews.xhtml'){
              final bytes=await zip.bytes(entry,limit:maxChapterXml);
              final doc=XmlDocument.parse(utf8.decode(bytes));
              if(await append(doc,'')){changed.add(entry.name);await xml(entry.name,doc);}
              else{await writer.document(entry.name,bytes);}
            }else if(entry.name=='EPUB/package.opf'){
              // Defer OPF until every new image asset has been registered.
              continue;
            }
            else if(entry.name=='EPUB/nav.xhtml'&&nav!=null){await xml(entry.name,nav);}
            else if(entry.name!=_lineage){await writer.entry(entry.name,zip.read(entry));}
            if(await out.position()>BoundedEpubZip.maxArchiveBytes)throw StateError('输出 EPUB 超过2 GiB');
          }
          if(newBookDoc!=null)await xml('EPUB/reviews.xhtml',newBookDoc);
          if(opfChanged){changed.add('EPUB/package.opf');await xml('EPUB/package.opf',opf);}
          else{await writer.entry('EPUB/package.opf',zip.read(zip.require('EPUB/package.opf')));}
          for(final e in addedAssets.entries){await writer.entry(e.key,Stream.value(e.value));}
          if(consumedImages.length!=imageAttachments.length)throw StateError('部分图片未对应本轮新增评论，原文件保留；请核对评论身份');
          await writer.text(_lineage,jsonEncode({'version':1,'baseline':baseline.epubDigest,'book':book.bookId}));
          await writer.finish();
        }finally{await out.close();}
    }
    await writeBook();
    check();
    final verified=await BoundedEpubZip.open(output);
    pages.progress('核验成品评论、配图和脚注');
    final audit=IncrementalReviewAudit();
    await audit.verify(verified,book.bookId,{
      for(final entry in chapterPaths.entries)entry.key:book.catalog[entry.value].id,
    },expectedXmlHashes,maxChapterXml,check,onChapterChecked:(checked,total) {
      const phase = PublicationProgress.verify;
      if (phase.shouldReport(checked, total)) {
        pages.progress(phase.message(checked, total));
      }
      if (checked == total) pages.progress('正在核验资源、配图与收录数量');
    });
    if(audit.total!=original+added)throw StateError('成品实际评价数量不一致');
    final after={for(final e in verified.entries)e.name:e};
    if(!after.keys.toSet().containsAll({...addedAssets.keys,...expectedXmlHashes.keys})) {
      throw StateError('增量成品缺少预期资源');
    }
    for(final entry in zip.entries){
      if(changed.contains(entry.name))continue;
      final copied=after[entry.name];
      if(copied==null||copied.crc!=entry.crc||copied.size!=entry.size)throw StateError('未修改资源校验失败');
    }
    if(fileDigestSync(source.path)!=digest)throw StateError('原 EPUB 在处理期间发生变化');
    check();
    final bytes=await output.length();
    final report=IncrementalEpubReport(original,added,duplicates,unlocated,all-processed,bytes,
        conflicts:conflicts,verified:Map.unmodifiable(audit.metrics));
    final outputDigest=fileDigestSync(output.path);
    return (report,outputDigest,digest);
  };
}
