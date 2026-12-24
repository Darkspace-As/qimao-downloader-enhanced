import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart' show Archive, ArchiveFile, ZipDecoder;
import 'package:swiftcat_downloader/enhanced/epub_zip.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:swiftcat_downloader/enhanced/reviews/bounded_epub_zip.dart';
import 'package:swiftcat_downloader/enhanced/reviews/incremental_review_epub.dart';
import 'package:swiftcat_downloader/enhanced/reviews/long_review_store.dart';
import 'package:swiftcat_downloader/enhanced/reviews/review.dart';
import 'package:swiftcat_downloader/enhanced/download/epub_source_snapshot.dart';
import 'package:swiftcat_downloader/enhanced/download/download_epub.dart';
import 'package:swiftcat_downloader/enhanced/download/review_epub_audit.dart';
import 'package:swiftcat_downloader/enhanced/download/epub_review_recovery.dart';
import 'package:swiftcat_downloader/models/book.dart';
import 'package:swiftcat_downloader/enhanced/epub3_exporter.dart';
import '../tool/benchmark_illustrated_supplement.dart' show picture;

void main(){
  test('RC17 retains original review pictures, chapter illustrations and old comment nodes',() async {
    sqfliteFfiInit();
    final dir=await Directory.systemTemp.createTemp('rc17-images-');
    final store=await LongReviewStore.open(databaseFactoryFfi,'${dir.path}/temp.sqlite');
    EpubSourceSnapshot.configureDirectory(dir.path);
    addTearDown(()async{await store.close();await dir.delete(recursive:true);});
    final book=Book(bookId:'pictures',title:'原创图书',author:'原创',intro:'',wordsNum:0,tags:'',imgUrl:'',
      catalog:[BookChapter(id:'c',title:'章',sort:1)]);
    const texts={'c':'原创正文'};
    final png=base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/eWQAAAAASUVORK5CYII=');
    final old=Review(type:ReviewType.paragraph,bookId:'pictures',chapterId:'c',id:'old',
      body:'旧图片评论',anchor:ReviewAnchor(index:0,text:'原创正文'));
    const settings=DownloadEpubOptions(bookReviews:false,paragraphReviewLimit:2);
    final initial=buildDownloadEpub(book,texts,options:settings,cover:png,
      chapterImages:{'c':[EpubIllustration(bytes:png)]},
      reviews:DownloadReviewData(paragraphComplete:true,reviews:[old],images:{old:[EpubIllustration(bytes:png)]}));
    final source=File('${dir.path}/old.epub');await source.writeAsBytes(initial.bytes);
    await EpubSourceSnapshot.save(initial.bytes,EpubSourceSnapshot(book,texts,settings,png));
    final reader=await EpubSourceSnapshot.open(source.path);
    final recovered = await reader.readReviews();
    expect(recovered.hasImages, isTrue);
    expect(recovered.hasBodyIllustrations, isTrue);
    expect(recovered.supportsLosslessMerge, isTrue);
    final fresh=Review(type:ReviewType.paragraph,bookId:'pictures',chapterId:'c',id:'new',
      body:'新增文字评论',anchor:ReviewAnchor(index:0,text:'原创正文'));
    await store.add([old,fresh]);
    final output=File('${dir.path}/new.epub');
    final interrupted=File('${dir.path}/interrupted.epub');
    await expectLater(IncrementalReviewEpub.merge(store,reader,source,interrupted,
      beforeCommit:(report,digest) async {
        final pending=await dir.list().where((e)=>e is Directory && e.path.contains('.rc17-merge-')).single;
        final file=File('${pending.path}/book.epub');
        final bytes=await file.readAsBytes();
        bytes.last^=1;
        await file.writeAsBytes(bytes,flush:true);
      }),throwsStateError);
    expect(await interrupted.exists(),isFalse);
    final report=await IncrementalReviewEpub.merge(store,reader,source,output,
      imageAttachments:{IncrementalReviewEpub.imageIdentity(fresh):[png]});
    expect(report.original,1);expect(report.added,1);expect(report.duplicates,1);
    expect(report.verified['rc17ParagraphRows'],2);
    expect(report.verified['rc17ParagraphImages'],2);
    // Corruption in an untouched group must fail as well. Repack to keep
    // ZIP CRCs valid, then retry with an empty local collection.
    await store.deleteBook(book.bookId);
    for (final broken in ['link','picture','visible','bubble','label','heading']) {
      final modified=Archive();
      for(final entry in ZipDecoder().decodeBytes(await output.readAsBytes()).files){
        if (broken=='bubble' && entry.name=='EPUB/images/comment-marker-2.svg'){
          modified.add(ArchiveFile.string(entry.name,utf8.decode(entry.content).replaceFirst('>2</text>', '>9</text>')));
        }else if(entry.name=='EPUB/text/chapter-1.xhtml' && broken!='picture' && broken!='bubble'){
          final current=utf8.decode(entry.content);
          final updated=broken=='link'
              ? current.replaceFirst('href="#review-group-1-ref"', 'href="#missing"')
              : broken=='label' ? current.replaceFirst('已收录的 2 条','已收录的 9 条')
              : broken=='heading' ? current.replaceFirst('本段评论（2 条）','本段评论（9 条）')
              : current.replaceFirst('新增文字评论','成品正文被替换');
          expect(updated,isNot(current));
          modified.add(ArchiveFile.string(entry.name,updated));
        }else if(broken=='picture'&&entry.name.startsWith('EPUB/images/rc18-')){
          modified.add(ArchiveFile.bytes(entry.name,[...png,1]));
        }else{
          modified.add(entry);
        }
      }
      final damaged=await File('${dir.path}/$broken.epub').writeAsBytes(encodeEpubZip(modified));
      final rejected=File('${dir.path}/rejected-$broken.epub');
      await expectLater(IncrementalReviewEpub.merge(store,reader,damaged,rejected),throwsStateError);
      expect(await rejected.exists(),isFalse);
      if(broken=='heading'){
        await store.add([Review(type:ReviewType.paragraph,bookId:'pictures',chapterId:'c',id:'third',
          body:'不能用第三次补评掩盖标题错误',anchor:old.anchor)]);
        await expectLater(IncrementalReviewEpub.merge(store,reader,damaged,rejected),throwsStateError);
        expect(await rejected.exists(),isFalse);
        await store.deleteBook(book.bookId);
      }
    }
    final a=await BoundedEpubZip.open(source),b=await BoundedEpubZip.open(output);
    for(final e in a.entries.where((e)=>e.name.startsWith('EPUB/images/'))){
      expect(await a.bytes(e),await b.bytes(b.require(e.name)));
    }
    final html=utf8.decode(await b.bytes(b.require('EPUB/text/chapter-1.xhtml')));
    expect(html,contains('旧图片评论'));expect(html,contains('新增文字评论'));
    expect(html,contains('review-image'));expect(html,contains('illustration'));
    expect(html,contains('../images/comment-marker-2.svg'));
    expect(html,contains('查看本段已收录的 2 条段评'));
    final marker=b.require('EPUB/images/comment-marker-2.svg');
    expect(utf8.decode(await b.bytes(marker)),contains('>2</text>'));
    expect(utf8.decode(await b.bytes(b.require('EPUB/package.opf'))),contains('images/comment-marker-2.svg'));
    // An incremental book can also become the baseline of a normal supplement.
    final next = EpubReviewRecovery.read(await output.readAsBytes(), book);
    expect(next.supportsLosslessMerge, isTrue);
    expect(next.media.reviewCount, 2);
    final normal = buildDownloadEpub(book, texts, options: settings,
      reviews: const DownloadReviewData(paragraphComplete:true),
      preservedReviews: next.rows, preservedMedia: next.media);
    final verified = EpubReviewRecovery.read(normal.bytes, book);
    EpubReviewRecovery.verifyPreserved(verified, next.rows, media: next.media);
    expect(verified.media.chapterCount, 1);
    expect(verified.media.cover!.bytes, png);
    expect(normal.paragraphImageCount, 2);
    final newImages=b.entries.where((e)=>e.name.startsWith('EPUB/images/rc18-')).toList();
    expect(newImages.length,1);expect(await b.bytes(newImages.single),png);
    expect(utf8.decode(await b.bytes(b.require('EPUB/package.opf'))),contains(newImages.single.name.substring(5)));
    const sampleDir=String.fromEnvironment('RC18_SAMPLE_DIR');
    if(sampleDir.isNotEmpty){await Directory(sampleDir).create(recursive:true);await output.copy('$sampleDir/sample-rc18-incremental.epub');}
  });

  test('incremental book-review pictures remain compatible with final audit', () async {
    sqfliteFfiInit();
    final dir = await Directory.systemTemp.createTemp('rc27-book-images-');
    final store = await LongReviewStore.open(databaseFactoryFfi, '${dir.path}/temp.sqlite');
    EpubSourceSnapshot.configureDirectory(dir.path);
    addTearDown(() async { await store.close(); await dir.delete(recursive: true); });
    final book = Book(bookId: 'book-images', title: '原创图书', author: '原创',
      intro: '', wordsNum: 0, tags: '', imgUrl: '', catalog: [BookChapter(id: 'c', title: '章', sort: 1)]);
    const texts = {'c': '原创正文'};
    const options = DownloadEpubOptions(bookReviews: false, paragraphReviews: false);
    final initial = buildDownloadEpub(book, texts, options: options);
    final source = File('${dir.path}/source.epub');
    await source.writeAsBytes(initial.bytes);
    await EpubSourceSnapshot.save(initial.bytes, EpubSourceSnapshot(book, texts, options, null));
    final reader = await EpubSourceSnapshot.open(source.path);
    final row = Review(type: ReviewType.book, bookId: book.bookId, source: 'synthetic',
      id: 'r1', body: '原创书评');
    await store.add([row]);
    final png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/eWQAAAAASUVORK5CYII=');
    final target = File('${dir.path}/target.epub');
    final report = await IncrementalReviewEpub.merge(store, reader, source, target,
      imageAttachments: {IncrementalReviewEpub.imageIdentity(row): [png]});
    expect(report.added, 1);
    final audit = ReviewEpubAudit.inspect(await target.readAsBytes());
    expect(audit.warnings, isEmpty);
    expect(audit.bookRows, 1);
    expect(audit.bookTextRows, 1);
    expect(audit.bookImageRows, 1);
    expect(await source.readAsBytes(), initial.bytes);
    final repeated = File('${dir.path}/repeated.epub');
    final again = await IncrementalReviewEpub.merge(store, reader, target, repeated,
      imageAttachments: {IncrementalReviewEpub.imageIdentity(row): [png]});
    expect(again.added,0);
    expect(again.duplicates,1);
    expect(ReviewEpubAudit.inspect(await repeated.readAsBytes()).bookImageRows,1);
    final mismatch=File('${dir.path}/mismatch.epub');
    final conflict=await IncrementalReviewEpub.merge(store,reader,repeated,mismatch,
      imageAttachments:{IncrementalReviewEpub.imageIdentity(row):[[...png,1]]});
    expect(conflict.conflicts,1);
    expect(conflict.allCovered,isFalse);
    expect(conflict.added,0);
    expect(conflict.verified['rc17BookImages'],1);
    expect(EpubReviewRecovery.read(await mismatch.readAsBytes(),book).media.reviews.values.single.single.bytes,png);

    // The file path crosses isolates. Its Base64 field spans input chunks.
    final local = File('${dir.path}/input.json');
    final other = picture(611).bytes;
    final fromFile = File('${dir.path}/file.epub');
    await local.writeAsString(jsonEncode({'version': 1, 'images': [
      for (final bytes in [png, other]) {'review': row.toJson(), 'data': base64Encode(bytes)},
    ]}));
    final status = <String>[];
    final viaFile = await IncrementalReviewEpub.merge(store, reader, source, fromFile,
        imageFile: local, onProgress: status.add);
    expect(status, contains('正在读取并核验本地评论配图'));
    expect(status, containsAllInOrder([
      '正在增量合并，已处理 1/1 章', '核验成品评论、配图和脚注',
      '正在核验 EPUB，已检查 1/1 章', '正在核验资源、配图与收录数量',
    ]));
    expect(viaFile.verified['rc17BookImages'], 2);
    final raw = await fromFile.readAsBytes();
    final saved = EpubReviewRecovery.read(raw, book).media.reviews.values.single;
    expect(saved.map((e) => e.bytes), [png, other]);
    // Each image, path, manifest and CRC remains valid after swapping.
    final swapped = Archive();
    for (final entry in ZipDecoder().decodeBytes(raw).files) {
      if (entry.name != 'EPUB/reviews.xhtml') {
        swapped.add(entry);
        continue;
      }
      final first = sha256.convert(png).toString(), second = sha256.convert(other).toString();
      final xml = utf8.decode(entry.content);
      final changed = xml.replaceAll(first, 'temporary').replaceAll(second, first)
          .replaceAll('temporary', second);
      expect(changed, isNot(xml));
      swapped.add(ArchiveFile.string(entry.name, changed));
    }
    final altered = encodeEpubZip(swapped);
    expect(ReviewEpubAudit.inspect(altered).warnings, contains('评论图片归属或顺序不一致'));
    expect(() => EpubReviewRecovery.read(altered, book), throwsStateError);
    final broken = await File('${dir.path}/swapped.epub').writeAsBytes(altered);
    final rejected = File('${dir.path}/rejected.epub');
    await store.deleteBook(book.bookId);
    await expectLater(IncrementalReviewEpub.merge(store, reader, broken, rejected), throwsStateError);
    await local.writeAsString('{"version":1,"images":[{"data":"secret-invalid!"}]}');
    await expectLater(IncrementalReviewEpub.merge(store, reader, source, rejected, imageFile: local),
        throwsA(isA<StateError>().having((e) => e.message, 'safe error', '图片资料格式不正确')));
    expect(await rejected.exists(), isFalse);
    expect(await fromFile.readAsBytes(), raw);
  });

  const requested=int.fromEnvironment('RC17_ROWS',defaultValue:20);
  test('RC17 incremental merge preserves source, untouched XHTML and deduplicates across rounds',() async {
    if(!const [20,50000,100000,500000,1000000].contains(requested))throw ArgumentError('Unsupported scale');
    sqfliteFfiInit();
    final dir=await Directory.systemTemp.createTemp('rc17-test-');
    final store=await LongReviewStore.open(databaseFactoryFfi,'${dir.path}/temp.sqlite');
    EpubSourceSnapshot.configureDirectory(dir.path);
    addTearDown(()async{await store.close();await dir.delete(recursive:true);});
    final n=(requested+499)~/500;
    final catalog=[for(var i=0;i<=n;i++)BookChapter(id:'c$i',title:'章$i',sort:i+1)];
    final book=Book(bookId:'rc17',title:'原创长篇',author:'原创',intro:'',wordsNum:0,tags:'',imgUrl:'',catalog:catalog);
    final texts={for(final c in catalog)c.id:'正文 ${c.id}'};
    const settings=DownloadEpubOptions(bookReviews:false,paragraphReviews:false);
    final original=buildDownloadEpub(book,texts,options:settings);
    final source=File('${dir.path}/original.epub');await source.writeAsBytes(original.bytes);
    await EpubSourceSnapshot.save(original.bytes,EpubSourceSnapshot(book,texts,settings,null));
    final reader=await EpubSourceSnapshot.open(source.path);
    final before=(await sha256.bind(source.openRead()).first).toString();
    Review row(int i){
      final c=catalog[i~/500];
      return Review(type:ReviewType.paragraph,source:'synthetic',bookId:book.bookId,
        chapterId:c.id,id:'r$i',body:'原创评论 $i',anchor:ReviewAnchor(index:0,text:texts[c.id]!));
    }
    final watch=Stopwatch()..start();
    expect(await store.add(Iterable.generate(requested,row)),requested);
    final out=File('${dir.path}/merged.epub');
    final report=await IncrementalReviewEpub.merge(store,reader,source,out);
    expect(report.added,requested);expect(report.allCovered,isTrue);
    final zip=await BoundedEpubZip.open(out);
    final initial=await BoundedEpubZip.open(source);
    final untouched='EPUB/text/chapter-${n+1}.xhtml';
    expect(await zip.bytes(zip.require(untouched)),await initial.bytes(initial.require(untouched)));
    expect((await sha256.bind(source.openRead()).first).toString(),before);
    if(requested==20){
      final second=File('${dir.path}/second.epub');
      final again=await IncrementalReviewEpub.merge(store,reader,out,second);
      expect(again.original,requested);expect(again.duplicates,requested);expect(again.added,0);
      final cancelled=File('${dir.path}/cancelled.epub');
      await expectLater(IncrementalReviewEpub.merge(store,reader,second,cancelled,cancelled:()=>true),throwsStateError);
      expect(await cancelled.exists(),isFalse);
      expect(await store.count(book.bookId),requested);
      final changed=Review(type:ReviewType.paragraph,source:'synthetic',bookId:book.bookId,chapterId:catalog.first.id,id:'r0',body:'与原评论内容冲突',anchor:ReviewAnchor(index:0,text:texts[catalog.first.id]!));
      await store.add([changed]);
      final conflict=await IncrementalReviewEpub.merge(store,reader,second,File('${dir.path}/conflict.epub'));
      expect(conflict.conflicts,1);expect(conflict.allCovered,isFalse);expect(conflict.added,0);
    }
    // ignore: avoid_print
    print(jsonEncode({'rows':requested,'elapsedMs':watch.elapsedMilliseconds,'bytes':report.bytes,'peakRssBytes':ProcessInfo.maxRss}));
  },timeout:const Timeout(Duration(hours:8)));
}
