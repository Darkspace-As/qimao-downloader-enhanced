// SSLA v1.0 or later. Original offline interchange adapter.
import 'dart:convert';
import '../../models/book.dart';
import '../reviews/review.dart';
import 'download_epub.dart';

/// Explicitly authorized local data, not an upstream API response.
class FanqieNovelBundle {
  FanqieNovelBundle._(this.book, this.chapters, this.reviews, {this.bookReviewsComplete = false, this.websiteVisible = false});
  final bool bookReviewsComplete, websiteVisible;
  FanqieNovelBundle withSourceResult(bool complete) => FanqieNovelBundle._(book, chapters, reviews,
    bookReviewsComplete: complete, websiteVisible: true);
  final Book book;
  final Map<String, String> chapters;
  final List<Review> reviews;
  static const maxBytes = 20 * 1024 * 1024;

  static FanqieNovelBundle parse(String input) {
    if (utf8.encode(input).length > maxBytes) throw const FormatException('小说资料超过 20 MiB');
    final root = jsonDecode(input);
    if (root is! Map<String, dynamic> || root['version'] != 1 || root['source'] != 'fanqie') {
      throw const FormatException('需要 version:1、source:fanqie 的授权本地资料');
    }
    String field(Map<String, dynamic> object, String key, int limit) {
      final value = object[key];
      if (value is! String || value.trim().isEmpty || value.length > limit) {
        throw FormatException('$key 缺失或超限');
      }
      return value;
    }
    final id = field(root, 'bookId', 100);
    if (!RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(id)) throw const FormatException('书籍 ID 无效');
    final bookId = 'fanqie:$id';
    final rawChapters = root['chapters'];
    if (rawChapters is! List || rawChapters.isEmpty || rawChapters.length > 10000) {
      throw const FormatException('章节数量无效');
    }
    final chapters = <String, String>{};
    final catalog = <BookChapter>[];
    var words = 0;
    for (final row in rawChapters) {
      if (row is! Map<String, dynamic>) throw const FormatException('章节格式无效');
      final chapterId = field(row, 'id', 100);
      if (!RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(chapterId) || chapters.containsKey(chapterId)) {
        throw const FormatException('章节 ID 无效或重复');
      }
      final content = field(row, 'content', 2000000);
      words += content.length;
      if (words > 6000000) throw const FormatException('正文超过本地导出内存保护上限');
      chapters[chapterId] = content;
      catalog.add(BookChapter(id: chapterId, title: field(row, 'title', 500), sort: catalog.length + 1,
        volume: row['volume'] == null ? null : field(row, 'volume', 500)));
    }
    final rawReviews = root['reviews'] ?? const [];
    if (rawReviews is! List || rawReviews.length > 10000) throw const FormatException('书评数量无效');
    final reviews = <Review>[];
    final seen = <String>{};
    for (final raw in rawReviews) {
      if (raw is! Map<String, dynamic>) throw const FormatException('书评格式无效');
      final review = Review.fromJson(raw);
      if (review.type != ReviewType.book || review.bookId != id || review.source != 'fanqie' ||
          review.id == null || review.id!.isEmpty || review.id!.length > 200 ||
          (review.body?.length ?? 0) > 20000 || (review.nickname?.length ?? 0) > 500 ||
          (review.body?.trim().isNotEmpty != true && review.rating == null)) {
        throw const FormatException('仅支持同一本番茄小说的真实书评记录');
      }
      if (!seen.add(review.id!)) continue;
      reviews.add(Review(type: ReviewType.book, id: review.id, source: 'fanqie', bookId: bookId,
        body: review.body, nickname: review.nickname, rating: review.rating, likes: review.likes, time: review.time));
    }
    final book = Book(bookId: bookId, title: field(root, 'title', 500), author: field(root, 'author', 500),
      intro: root['intro'] == null ? '' : field(root, 'intro', 10000), wordsNum: words, tags: '', imgUrl: '',
      catalog: List.unmodifiable(catalog));
    return FanqieNovelBundle._(book, Map.unmodifiable(chapters), List.unmodifiable(reviews));
  }

  /// Import an existing UTF-8 novel export. Keep the original text, including
  /// any preface; detected chapter boundaries are only a local heuristic.
  static FanqieNovelBundle fromTxt(String text, {required String id,
      required String title, required String author}) {
    if (utf8.encode(text).length > maxBytes || text.contains('\u0000')) {
      throw const FormatException('TXT 文件无效或过大');
    }
    final lines = text.replaceFirst('\uFEFF', '').replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');
    final heading = RegExp(r'^[ \t　]*(第[0-9零〇一二三四五六七八九十百千万两]+[章节回卷][^\n]{0,100}|番外[^\n]{0,80})[ \t　]*$');
    final parts = <Map<String, dynamic>>[];
    var label = '正文';
    var body = <String>[];
    void flush() {
      final content = body.join('\n');
      if (content.trim().isNotEmpty) {
        parts.add({'id': 'local-${parts.length + 1}', 'title': label, 'content': content});
      }
      body = [];
    }
    for (final line in lines) {
      if (heading.hasMatch(line)) {
        flush();
        label = line.trim();
      }
      body.add(line);
    }
    flush();
    return parse(jsonEncode({'version': 1, 'source': 'fanqie', 'bookId': id,
      'title': title, 'author': author, 'chapters': parts}));
  }

  /// Import only normalized book reviews of the same source and book.
  FanqieNovelBundle withReviewFile(String input) {
    if (utf8.encode(input).length > maxBytes) throw const FormatException('书评文件过大');
    final data = ReviewBatch.importJson(input);
    if (data.issues.isNotEmpty || data.reviews.length > 10000) {
      throw const FormatException('书评 JSON 不完整或超限');
    }
    final originalId = book.bookId.substring('fanqie:'.length);
    final merged = <String, Review>{for (final row in reviews) row.id!: row};
    for (final row in data.reviews) {
      if (row.type != ReviewType.book || row.source != 'fanqie' || row.bookId != originalId ||
          row.id == null || row.id!.isEmpty || row.id!.length > 200 ||
          (row.body?.length ?? 0) > 20000 || (row.nickname?.length ?? 0) > 500 ||
          (row.body?.trim().isNotEmpty != true && row.rating == null)) {
        throw const FormatException('书评必须属于当前番茄书籍 ID');
      }
      merged[row.id!] = Review(type: ReviewType.book, id: row.id, source: 'fanqie',
        bookId: book.bookId, body: row.body, nickname: row.nickname,
        rating: row.rating, likes: row.likes, time: row.time);
    }
    if (merged.length > 10000) throw const FormatException('书评数量超限');
    return FanqieNovelBundle._(book, chapters, List.unmodifiable(merged.values));
  }

  DownloadEpubResult exportEpub(DownloadEpubOptions defaults, int first, int last) {
    final selected = selectBook(first, last);
    final settings = defaults.toJson();
    settings['paragraphReviews'] = false;
    final title = Map<String, dynamic>.from(defaults.titlePage.toJson());
    title['platform'] = '番茄小说';
    title['tagBookId'] = null;
    title['selectedTags'] = <String>[];
    settings['titlePage'] = title;
    return buildDownloadEpub(selected, chapters,
      options: DownloadEpubOptions.fromJson(settings, allowWithoutReviews: true),
      reviews: DownloadReviewData(reviews: reviews, bookComplete: bookReviewsComplete,
        sourceWarnings: websiteVisible ? const ['正文仅为官网可见范围，不保证与 App 全文一致'] : const []));
  }

  Book selectBook(int first, int last) {
    if (first < 1 || last < first || last > book.catalog.length) throw RangeError('章节范围无效');
    return book.copyWith(catalog: book.catalog.sublist(first - 1, last));
  }
}
