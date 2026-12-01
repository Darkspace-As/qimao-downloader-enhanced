// SSLA v1.0 or later; non-commercial. Added 2026-12-01.
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../models/book.dart';
import '../../ui/screens/offline_epub_import.dart';
import '../../ui/screens/review_tools_body.dart';
import '../reviews/review.dart';
import '../reviews/review_epub_exporter.dart';
import '../txt_exporter.dart';
import 'library_store.dart';

enum LibraryExportFormat { txt, epub }

class LibraryExportResult {
  const LibraryExportResult(this.name, this.bytes, this.warnings);
  final String name;
  final Uint8List bytes;
  final List<String> warnings;
}

/// Export the exact stored book, not a separate user-selected copy.
/// Global typography settings can be passed from the existing ExportStore.
Future<LibraryExportResult> exportLibraryBook({
  required LibraryBook book,
  required String source,
  required LibraryExportFormat format,
  Iterable<Review> reviews = const [],
  ReviewEpubMode reviewMode = ReviewEpubMode.disabled,
  TxtConfiguration txt = const TxtConfiguration(),
  EpubConfiguration epub = const EpubConfiguration(),
  String? css,
}) async {
  final body = ReviewToolsBody.parse(source);
  if (body.bookId != book.id) throw const FormatException('书籍与正文 ID 不一致');
  final root = jsonDecode(source.replaceFirst(RegExp('^\uFEFF'), '')) as Map<String, dynamic>;
  final intro = optionalImportText(root, 'intro');
  final description = optionalImportText(root, 'description');
  if (intro != null && description != null && intro != description) {
    throw const FormatException('intro 与 description 不一致');
  }
  final author = book.author.isEmpty ? '未提供作者' : book.author;
  final catalog = <BookChapter>[];
  final contents = <String, String>{};
  final rows = <Map<String, dynamic>>[];
  for (final raw in root['chapters'] as List) {
    final row = raw as Map<String, dynamic>;
    final id = row['id'] as String;
    if (id != id.trim()) throw const FormatException('章节 ID 不可含首尾空白，请先修正正文');
    final paragraphs = body.chapters[id]!;
    if (format == LibraryExportFormat.epub && reviewMode != ReviewEpubMode.disabled &&
        paragraphs.any((p) => p.contains('\n') || p.contains('\r'))) {
      throw const FormatException('段落数组含内部换行，无法保证评论锚点一致；请使用无评论导出或修正原始段落');
    }
    final supplied = body.titles[id];
    final title = supplied != null && supplied.trim().isNotEmpty ? supplied : id;
    contents[id] = paragraphs.join('\n');
    catalog.add(BookChapter(id: id, title: title, sort: catalog.length));
    rows.add({...row, 'id': id, 'title': title, 'content': contents[id]}..remove('paragraphs'));
  }
  final filename = safeExportName('${book.title} - $author');
  if (format == LibraryExportFormat.txt) {
    final model = Book(bookId: book.id, title: book.title, author: author,
      intro: intro ?? description ?? '', wordsNum: 0, tags: '', imgUrl: '', catalog: catalog);
    final updated = <String, String>{};
    for (final row in rows) {
      final time = strictImportTimestamp(row['updated']);
      if (time != null) updated[row['id'] as String] = time.toIso8601String();
    }
    final bytes = await compute(_txtBytes, (model, contents, updated, txt));
    return LibraryExportResult('$filename.txt', bytes, const []);
  }
  final selected = reviews.toList(growable: false);
  if (selected.any((r) => r.bookId != book.id)) {
    throw const FormatException('存在其他书籍的评论');
  }
  // Local image decoding is done before moving plain Dart export work
  // to a worker isolate; the original JSON and comments are not modified.
  final extras = await parseOfflineEpubExtras({...root, 'chapters': rows});
  final model = EpubBook(identifier: book.id, title: book.title, author: author,
    description: intro ?? description, copyright: extras.copyright,
    coverBytes: book.cover, chapters: extras.chapters);
  final result = await compute(_epubBytes, (model, selected, reviewMode, epub, css));
  return LibraryExportResult('$filename.epub', result.bytes, result.warnings);
}

Uint8List _txtBytes((Book, Map<String, String>, Map<String, String>, TxtConfiguration) input) =>
  Uint8List.fromList(TxtExporter(input.$4).merged(input.$1, input.$2, updated: input.$3));

ReviewEpubResult _epubBytes((EpubBook, List<Review>, ReviewEpubMode, EpubConfiguration, String?) input) =>
  ReviewEpubExporter().export(input.$1, reviews: input.$2, mode: input.$3,
    configuration: input.$4, css: input.$5);
