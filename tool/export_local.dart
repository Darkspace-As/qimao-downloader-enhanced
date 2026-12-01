import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:swiftcat_downloader/enhanced/epub3_exporter.dart' as epub;
import 'package:swiftcat_downloader/enhanced/txt_exporter.dart';
import 'package:swiftcat_downloader/enhanced/export_store.dart';
import 'package:swiftcat_downloader/models/book.dart';
import 'package:swiftcat_downloader/enhanced/reviews/review.dart';
import 'package:swiftcat_downloader/enhanced/reviews/review_epub_exporter.dart';

/// Usage: dart run tool/export_local.dart input.json output-directory
/// Input contains user-owned plain text; this tool never accesses the network.
Future<void> main(List<String> args) async {
  if (args.length != 2) {
    stderr.writeln('用法: dart run tool/export_local.dart input.json output-directory');
    exitCode = 64;
    return;
  }
  try {
    final j = jsonDecode(await File(args[0]).readAsString()) as Map<String,dynamic>;
    final rows = (j['chapters'] as List).cast<Map<String,dynamic>>();
    final chapters = <BookChapter>[];
    final contents = <String,String>{};
    for (var i=0;i<rows.length;i++) {
      final row = rows[i];
      final id = row['id'] as String;
      if (contents.containsKey(id)) throw FormatException('重复章节ID: $id');
      chapters.add(BookChapter(id:id,title:row['title'] as String,sort:i));
      contents[id] = row['content'] as String;
    }
    final book = Book(bookId:j['id'] as String,title:j['title'] as String,
      author:j['author'] as String,intro:j['intro'] as String? ?? '',
      wordsNum:0,tags:'',imgUrl:'',catalog:chapters);
    final store = ExportStore(Directory(args[1]));
    final config = j['txtSettings'] == null ? await store.loadTxt() :
      TxtConfiguration.fromJson(j['txtSettings'] as Map<String,dynamic>);
    final epubConfig = j['epubSettings'] == null ? await store.loadEpub() :
      epub.EpubConfiguration.fromJson(j['epubSettings'] as Map<String,dynamic>);
    final updated = <String,String>{for (final row in rows)
      if (row['updated'] != null) row['id'] as String: row['updated'] as String};
    final exporter = TxtExporter(config);
    final name = renderFilename(j['filenameTemplate'] as String? ?? '{书名} - {作者}', {
      '书名':book.title,'原名':j['originalTitle'] as String?, '作者':book.author,
      '书籍 ID':book.bookId,'书籍ID':book.bookId,'连载状态':j['status'] as String?,
      '章节数':'${chapters.length}','字数':j['wordCount']?.toString(),
      '更新时间':j['updated'] as String?,
    });
    var reviews = <Review>[];
    var reviewMode = ReviewEpubMode.disabled;
    try {
      final requested = j['reviewMode'] as String? ?? 'disabled';
      reviewMode = ReviewEpubMode.values.byName(requested);
      if (reviewMode != ReviewEpubMode.disabled && j['reviewsPath'] != null) {
        final file = File(j['reviewsPath'] as String);
        if (await file.length() > 20 * 1024 * 1024) throw const FormatException('评论文件超过20MB');
        final batch = ReviewBatch.importJson(await file.readAsString());
        reviews = batch.reviews.toList();
        for (final issue in batch.issues) { stderr.writeln('评论警告: $issue'); }
      }
    } catch (e) {
      stderr.writeln('评论输入不可用，继续导出正文: $e');
      reviewMode = ReviewEpubMode.disabled;
    }
    final result = ReviewEpubExporter().export(epub.EpubBook(
      identifier:book.bookId,title:book.title,author:book.author,description:book.intro,
      copyright:j['copyright'] as String?,
      chapters:[for(var i=0;i<chapters.length;i++) epub.EpubChapter(
        id:chapters[i].id,title:chapters[i].title,content:contents[chapters[i].id]!,
        volume:rows[i]['volume'] as String?,
        updated:rows[i]['updated'] == null ? null : DateTime.parse(rows[i]['updated'] as String))],
      coverBytes:j['coverPath'] == null
          ? (await store.loadCover(book.bookId) ?? await store.loadDefaultCover())
          : await File(j['coverPath'] as String).readAsBytes()),
      configuration:epubConfig, css: j['css'] as String?,
      reviews: reviews, mode: reviewMode);
    for (final warning in result.warnings) { stderr.writeln('评论警告: $warning'); }
    final bytes = result.bytes;
    final chapterArchive = Archive();
    for (final entry in exporter.separate(book,contents,updated:updated).entries) {
      chapterArchive.addFile(ArchiveFile(entry.key, entry.value.length, entry.value));
    }
    final folder = await store.writeExport({
      '$name.txt':exporter.merged(book,contents,updated:updated), '$name.epub':bytes,
      '$name-chapters.zip':ZipEncoder().encode(chapterArchive),
    });
    stdout.writeln('导出文件已写入: ${folder.path}');
    try {
      await store.saveTxt(config);
      await store.saveEpub(epubConfig);
    } catch (e) {
      stderr.writeln('文件导出成功，但设置保存失败: $e');
      exitCode = 2;
    }
  } catch (e) {
    stderr.writeln('导出失败: $e');
    exitCode = 1;
  }
}
