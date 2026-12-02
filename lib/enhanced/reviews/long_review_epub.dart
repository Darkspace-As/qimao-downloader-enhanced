// Full local review export. Bounded chapter reads, one SQLite page at a time.
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import '../download/epub_source_snapshot.dart';
import 'long_review_store.dart';
import 'review.dart';
import 'streaming_epub_zip.dart';

class LongReviewVolume {
  const LongReviewVolume(this.first,this.last,this.rows,this.bytes);
  final int first,last,rows,bytes;
}
class LongReviewExport {
  static const maxVolumeRows=100000;
  static const maxVolumeBytes=128*1024*1024;
  static const maxVolumeChapters=100;
  static String _escape(String value) {
    final cleaned=String.fromCharCodes(value.runes.where((c)=>c==9 || c==10 || c==13 ||
      (c>=32 && c<=0xd7ff) || (c>=0xe000 && c<=0xfffd) || (c>=0x10000 && c<=0x10ffff)));
    return const HtmlEscape(HtmlEscapeMode.element).convert(cleaned);
  }
  static String _start(String title)=>'<?xml version="1.0" encoding="UTF-8"?>'
    '<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" xml:lang="zh-CN">'
    '<head><title>'+_escape(title)+'</title><link rel="stylesheet" href="style.css" type="text/css"/></head><body>';
  static const _end='</body></html>';
  static Review _decode(Map<String,Object?> row) {
    final value=jsonDecode(row['payload'] as String) as Map<String,dynamic>;
    if(row['anchor_payload']!=null) value['anchor']=jsonDecode(row['anchor_payload'] as String);
    return Review.fromJson(value);
  }
  static Future<(int,int)> _stats(DatabaseExecutor db,String book,String chapter) async {
    final row=(await db.rawQuery('SELECT COUNT(*) AS n,COALESCE(SUM(bytes),0) AS b FROM records WHERE book=? AND chapter=?',[book,chapter])).single;
    return (row['n'] as int,row['b'] as int);
  }
  static Future<List<LongReviewVolume>> _plan(DatabaseExecutor db,EpubSnapshotReader reader) async {
    final book=reader.book;
    final bookStats=await _stats(db,book.bookId,'');
    if(bookStats.$1>maxVolumeRows || bookStats.$2>maxVolumeBytes) {
      throw StateError('书籍评价附录超出单卷安全范围，请先导出完整 JSONL/SQLite');
    }
    final plans=<LongReviewVolume>[];
    var first=1,rows=bookStats.$1,bytes=bookStats.$2;
    for(var i=0;i<book.catalog.length;i++) {
      final stats=await _stats(db,book.bookId,book.catalog[i].id);
      if(stats.$1>maxVolumeRows || stats.$2>maxVolumeBytes) {
        throw StateError('单章评论超出单卷安全范围，请使用完整 JSONL/SQLite');
      }
      if(i+1>first && (i+1-first>=maxVolumeChapters || rows+stats.$1>maxVolumeRows || bytes+stats.$2>maxVolumeBytes)) {
        plans.add(LongReviewVolume(first,i,rows,bytes));
        first=i+1; rows=0; bytes=0;
      }
      if(rows+stats.$1>maxVolumeRows || bytes+stats.$2>maxVolumeBytes) {
        // Book reviews have their own volume if adding the first chapter would exceed the bound.
        if(i==0 && first==1 && bookStats.$1>0) {
          plans.add(LongReviewVolume(0,0,rows,bytes)); rows=0; bytes=0;
        } else { throw StateError('分卷容量超限'); }
      }
      rows+=stats.$1; bytes+=stats.$2;
    }
    plans.add(LongReviewVolume(first,book.catalog.length,rows,bytes));
    return plans;
  }
  static Stream<Map<String,Object?>> _records(DatabaseExecutor db,String book,String chapter,{String? anchor,bool unanchored=false}) async* {
    var cursor=0;
    while(true) {
      final where=unanchored?' AND r.anchor IS NULL':anchor==null?'':' AND r.anchor=?';
      final rows=await db.rawQuery('SELECT r.seq,r.payload,a.payload AS anchor_payload FROM records r LEFT JOIN anchors a ON r.anchor=a.key WHERE r.book=? AND r.chapter=? AND r.seq>?'+where+' ORDER BY r.seq LIMIT 250',
        [book,chapter,cursor,if(anchor!=null && !unanchored) anchor]);
      if(rows.isEmpty) break;
      for(final row in rows) { cursor=row['seq'] as int; yield row; }
    }
  }
  static String _article(Review row,int serial,int? paragraph) {
    final back=paragraph==null?'':'<p><a href="#p-$paragraph">返回正文</a></p>';
    final body=row.body==null?'': '<p>'+_escape(row.body!)+'</p>';
    final meta=[if(row.nickname!=null) '昵称：'+row.nickname!,if(row.likes!=null) '点赞：'+row.likes!.toString(),
      if(row.rating!=null) row.isRatingOnly?row.evaluationLabel:'评分：'+row.rating!.toString(),if(row.isRatingOnly) '仅评分（无文字正文）'].map(_escape).join('　');
    return '<article id="note-$serial"><p class="meta">$meta</p>$body$back</article>';
  }
  static Stream<List<int>> _bookReviews(DatabaseExecutor db,String book,void Function() counted) async* {
    yield utf8.encode(_start('书籍评价')+'<h1>书籍评价（本地存档）</h1>');
    var serial=0;
    await for(final raw in _records(db,book,'')) {
      yield utf8.encode(_article(_decode(raw),++serial,null)); counted();
    }
    yield utf8.encode(_end);
  }
  static Stream<List<int>> _chapter(DatabaseExecutor db,String book,String chapter,String title,String text,
      void Function(bool) counted) async* {
    final paragraphs=text.replaceAll('\r\n','\n').replaceAll('\r','\n').split('\n');
    // Anchor table stores the original context once. Only anchors for this
    // chapter are loaded; actual review rows are streamed in indexed pages.
    final normalized=paragraphs.map(ReviewAnchor.normalize).toList();
    final positions=<String,List<int>>{};
    for(var i=0;i<normalized.length;i++) {
      if(normalized[i].isNotEmpty) positions.putIfAbsent(normalized[i],()=>[]).add(i);
    }
    int? locate(ReviewAnchor anchor) {
      final matches=positions[ReviewAnchor.normalize(anchor.text)]??const <int>[];
      if(matches.length==1)return matches.single;
      if(matches.isEmpty)return null;
      final before=ReviewAnchor.normalize(anchor.previousText??''),after=ReviewAnchor.normalize(anchor.nextText??'');
      if(before.isEmpty && after.isEmpty)return null;
      final filtered=matches.where((i)=>(before.isEmpty || (i>0 && normalized[i-1]==before)) &&
        (after.isEmpty || (i+1<normalized.length && normalized[i+1]==after))).take(2).toList();
      return filtered.length==1?filtered.single:null;
    }
    final groups=<int,List<String>>{},counts=<int,int>{};
    final unresolved=<String>[];
    var lastAnchor='';
    while(true) {
      final anchorRows=await db.rawQuery('SELECT a.key,a.payload,COUNT(r.seq) AS n FROM records r JOIN anchors a ON r.anchor=a.key WHERE r.book=? AND r.chapter=? AND r.anchor>? GROUP BY a.key,a.payload ORDER BY a.key LIMIT 250',[book,chapter,lastAnchor]);
      if(anchorRows.isEmpty)break;
      for(final raw in anchorRows) {
        final anchor=ReviewAnchor.fromJson(jsonDecode(raw['payload'] as String) as Map<String,dynamic>);
        final index=locate(anchor);
        final key=raw['key'] as String;
        lastAnchor=key;
        if(index==null) { unresolved.add(key); }
        else { groups.putIfAbsent(index,()=>[]).add(key); counts.update(index,(n)=>n+(raw['n'] as int),ifAbsent:()=>raw['n'] as int); }
      }
    }
    yield utf8.encode(_start(title)+'<h1>'+_escape(title)+'</h1>');
    for(var i=0;i<paragraphs.length;i++) {
      final link=groups.containsKey(i)?' <a epub:type="noteref" href="#group-$i">[段评 '+counts[i].toString()+']</a>':'';
      yield utf8.encode('<p id="p-$i">'+_escape(paragraphs[i])+link+'</p>');
    }
    var serial=0;
    for(final entry in groups.entries) {
      final i=entry.key;
      yield utf8.encode('<aside epub:type="footnote" id="group-$i"><h2>本段评论</h2><p><a href="#p-$i">返回正文</a></p>');
      for(final key in entry.value) {
        await for(final row in _records(db,book,chapter,anchor:key)) {
          yield utf8.encode(_article(_decode(row),++serial,i)); counted(true);
        }
      }
      yield utf8.encode('</aside>');
    }
    if(unresolved.isNotEmpty) {
      yield utf8.encode('<section><h2>未能唯一定位的评论</h2>');
      for(final key in unresolved) {
        await for(final row in _records(db,book,chapter,anchor:key)) {
          yield utf8.encode(_article(_decode(row),++serial,null)); counted(false);
        }
      }
      yield utf8.encode('</section>');
    }
    var heading=false;
    await for(final row in _records(db,book,chapter,unanchored:true)) {
      if(!heading) { yield utf8.encode('<section><h2>章节评价（无段落定位）</h2>'); heading=true; }
      yield utf8.encode(_article(_decode(row),++serial,null)); counted(false);
    }
    if(heading) yield utf8.encode('</section>');
    yield utf8.encode(_end);
  }
  /// A new directory is committed only after every volume is written and
  /// row counts agree with the consistent database view. No source EPUB changes.
  static Future<int> export(LongReviewStore store,EpubSnapshotReader reader,Directory target,
      {void Function(String)? onProgress}) async {
    if(await target.exists()) throw StateError('输出目录已存在');
    final pending=await target.parent.createTemp('.long-epub-');
    try {
      final count=await store.readSnapshot((db) async {
        final plans=await _plan(db,reader);
        final summaries=<Map<String,Object?>>[];
        var written=0;
        for(var i=0;i<plans.length;i++) {
          final volume=plans[i], number=i+1;
          onProgress?.call('正在导出第 $number 卷 / '+plans.length.toString());
          final filename='volume-'+number.toString().padLeft(4,'0')+'.epub';
          final file=File(p.join(pending.path,filename));
          final out=await file.open(mode:FileMode.write);
          var actual=0,unlocated=0;
          final includeBook=i==0;
          try {
            final zip=StreamingEpubZip(out);
            await zip.text('mimetype','application/epub+zip');
            await zip.text('META-INF/container.xml','<?xml version="1.0"?><container xmlns="urn:oasis:names:tc:opendocument:xmlns:container" version="1.0"><rootfiles><rootfile full-path="EPUB/package.opf" media-type="application/oebps-package+xml"/></rootfiles></container>');
            await zip.text('EPUB/style.css','body{line-height:1.8;margin:5%;overflow-wrap:anywhere}p{white-space:pre-wrap}article{border-top:1px solid #aaa;margin:1em 0}a{color:#467b86}aside{margin:2em 0}.meta{font-size:.9em}');
            final manifest=StringBuffer('<item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/><item id="css" href="style.css" media-type="text/css"/>');
            final spine=StringBuffer(),nav=StringBuffer();
            if(includeBook) {
              manifest.write('<item id="reviews" href="reviews.xhtml" media-type="application/xhtml+xml"/>');
              spine.write('<itemref idref="reviews"/>'); nav.write('<li><a href="reviews.xhtml">书籍评价</a></li>');
              await zip.entry('EPUB/reviews.xhtml',_bookReviews(db,reader.book.bookId,()=>actual++));
            }
            if(volume.first>0) {
              for(var j=volume.first;j<=volume.last;j++) {
                final snapshot=await reader.readRange(j,j);
                final chapter=snapshot.book.catalog.single;
                final id='chapter-$j';
                manifest.write('<item id="$id" href="$id.xhtml" media-type="application/xhtml+xml"/>');
                spine.write('<itemref idref="$id"/>');
                nav.write('<li><a href="$id.xhtml">'+_escape(chapter.title)+'</a></li>');
                await zip.entry('EPUB/$id.xhtml',_chapter(db,reader.book.bookId,chapter.id,chapter.title,
                  snapshot.chapters[chapter.id]!, (located){actual++; if(!located) unlocated++;}));
              }
            }
            final title=reader.book.title+' · 第 $number 卷（完整本地评价）';
            await zip.text('EPUB/nav.xhtml',_start(title)+'<nav epub:type="toc" id="toc"><h1>目录</h1><ol>'+nav.toString()+'</ol></nav>'+_end);
            final identifier=sha256.convert(utf8.encode(reader.book.bookId+'-local-volume-$number')).toString();
            final modified=DateTime.now().toUtc().toIso8601String().split('.').first+'Z';
            await zip.text('EPUB/package.opf','<?xml version="1.0" encoding="UTF-8"?><package xmlns="http://www.idpf.org/2007/opf" unique-identifier="uid" version="3.0"><metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:identifier id="uid">urn:sha256:$identifier</dc:identifier><dc:title>'+_escape(title)+'</dc:title><dc:creator>'+_escape(reader.book.author)+'</dc:creator><dc:language>zh-CN</dc:language><meta property="dcterms:modified">$modified</meta></metadata><manifest>'+manifest.toString()+'</manifest><spine>'+spine.toString()+'</spine></package>');
            if(actual!=volume.rows) throw StateError('分卷实际记录计数不一致');
            await zip.finish();
          } finally { await out.close(); }
          final digest=(await sha256.bind(file.openRead()).first).toString();
          summaries.add({'file':filename,'first':volume.first,'last':volume.last,'reviews':actual,
            'unlocatedOrChapterOnly':unlocated,'sha256':digest,'bytes':await file.length()});
          written+=actual;
        }
        final all=await storeCount(db,reader.book.bookId);
        await File(p.join(pending.path,'manifest.json')).writeAsString(jsonEncode({
          'version':1,'bookId':reader.book.bookId,'archivedRows':all,'writtenRows':written,
          'outsideCatalogRows':all-written,'volumes':summaries,'mode':'local-archive-only','sourceCompleteness':'unknown'}),flush:true);
        return plans.length;
      });
      if(await target.exists()) throw StateError('输出目录已存在');
      await pending.rename(target.path);
      return count;
    } finally { if(await pending.exists()) await pending.delete(recursive:true); }
  }
  static Future<int> storeCount(DatabaseExecutor db,String book) async =>
    (await db.rawQuery('SELECT COUNT(*) AS n FROM records WHERE book=?',[book])).single['n'] as int;
}
