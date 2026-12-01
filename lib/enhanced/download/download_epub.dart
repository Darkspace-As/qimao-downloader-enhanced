// SSLA v1.0 or later; non-commercial.
import 'dart:typed_data';

import '../../models/book.dart';
import '../reviews/review.dart';
import '../reviews/review_exporter.dart';
import '../reviews/review_epub_exporter.dart';
export '../reviews/review_exporter.dart' show ReviewSort;

enum DownloadEpubLayout { sample, compact, loose }
enum DownloadReviewMarker { bubble, topRight, bottomRight, number, text }

class DownloadEpubOptions {
  const DownloadEpubOptions({
    this.layout = DownloadEpubLayout.sample,
    this.marker = DownloadReviewMarker.bubble,
    this.bookReviews = true, this.paragraphReviews = true,
    this.cover = true, this.commentImages = true,
    this.allowWithoutReviews = false,
    this.bookReviewLimit = 20, this.paragraphReviewLimit = 3,
    this.sort = ReviewSort.hot,
  });
  final DownloadEpubLayout layout;
  final DownloadReviewMarker marker;
  final bool bookReviews, paragraphReviews, cover, commentImages, allowWithoutReviews;
  final int bookReviewLimit, paragraphReviewLimit;
  final ReviewSort sort;
  void validate() {
    if (bookReviewLimit < 1 || bookReviewLimit > 100 || paragraphReviewLimit < 1 || paragraphReviewLimit > 20) {
      throw ArgumentError('评论数量超出范围');
    }
  }
  bool get wantsReviews => bookReviews || paragraphReviews;
  EpubConfiguration get typography => switch (layout) {
    DownloadEpubLayout.sample => const EpubConfiguration(paragraphSpacing: .6),
    DownloadEpubLayout.compact => EpubConfiguration.compact,
    DownloadEpubLayout.loose => EpubConfiguration.loose,
  };
}

/// An authorized source must explicitly report whether each requested class
/// was obtained completely. An empty complete result differs from unavailable.
class DownloadReviewData {
  const DownloadReviewData({
    this.reviews = const [], this.bookComplete = false,
    this.paragraphComplete = false, this.images = const {},
  });
  final List<Review> reviews;
  /// Keys are the same Review instances as the reviews list; bytes are local, authorized assets.
  final Map<Review, List<EpubIllustration>> images;
  final bool bookComplete, paragraphComplete;
}

typedef DownloadReviewSource = Future<DownloadReviewData> Function(
  Book book, DownloadEpubOptions options);

class DownloadEpubResult {
  const DownloadEpubResult(this.bytes, this.warnings, this.bookReviewCount, this.paragraphReviewCount);
  final Uint8List bytes;
  final List<String> warnings;
  final int bookReviewCount, paragraphReviewCount;
}

/// Pure bridge from acquired, authorized chapter text to the same EPUB3 engine
/// used for local export. Missing or blank chapters must never count as success.
DownloadEpubResult buildDownloadEpub(Book book, Map<String, String> chapters, {
  required DownloadEpubOptions options, DownloadReviewData reviews = const DownloadReviewData(),
  List<int>? cover, DateTime? modified,
  Map<String, List<EpubIllustration>> chapterImages = const {},
}) {
  options.validate();
  final missing = book.catalog.where((c) => chapters[c.id]?.trim().isNotEmpty != true).toList();
  if (book.catalog.isEmpty || missing.isNotEmpty) {
    throw StateError('正文不完整：缺少或空白 ${missing.length} 章');
  }
  final warnings = <String>[];
  if (options.bookReviews && !reviews.bookComplete) warnings.add('书评来源不可用或未完整取得');
  if (options.paragraphReviews && !reviews.paragraphComplete) warnings.add('段评来源不可用或未完整取得');
  if (warnings.isNotEmpty && !options.allowWithoutReviews) {
    throw StateError(warnings.join('；'));
  }
  final ids = book.catalog.map((c) => c.id).toSet();
  final rows = ReviewExporter.select(reviews.reviews, bookId: book.bookId, sort: options.sort);
  final selected = <Review>[];
  if (options.bookReviews) {
    selected.addAll(rows.where((r) => r.type == ReviewType.book).take(options.bookReviewLimit));
  }
  if (options.paragraphReviews) {
    final paragraphs = <String, List<String>>{};
    final counts = <(String, int), int>{};
    for (final r in rows.where((r) => r.type == ReviewType.paragraph)) {
      final id = r.chapterId;
      if (id == null || !ids.contains(id)) {
        warnings.add('有段评缺少有效章节，未收录');
        continue;
      }
      final text = paragraphs.putIfAbsent(id, () => chapters[id]!
        .replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n'));
      final match = r.anchor?.locate(text);
      if (match == null || match.index == null) {
        selected.add(r); // exporter reports unresolved notes instead of guessing a position
        continue;
      }
      final key = (id, match.index!);
      final count = counts[key] ?? 0;
      if (count < options.paragraphReviewLimit) {
        selected.add(r);
        counts[key] = count + 1;
      }
    }
  }
  if (warnings.isNotEmpty && !options.allowWithoutReviews) {
    throw StateError(warnings.join('；'));
  }
  final config = options.typography;
  final epub = EpubBook(identifier: book.bookId, title: book.title, author: book.author,
    description: book.intro, coverBytes: options.cover ? cover : null,
    infoFields: {'书名': book.title, '作者': book.author, '书籍 ID': book.bookId,
      '章节数': '${book.catalog.length}', if (book.wordsNum > 0) '字数': '${book.wordsNum}',
      if (book.tags.trim().isNotEmpty) '标签': book.tags},
    chapters: book.catalog.map((c) => EpubChapter(id: c.id, title: c.title,
      content: chapters[c.id]!, volume: c.volume,
      illustrations: chapterImages[c.id] ?? const [])).toList());
  final css = '''${Epub3Exporter.stylesheet}${config.toCss()}
h1 { font-size: 1.2em; text-align: center; margin: 0 0 1.2em; }
.review p, .review-backlink, .no-indent { text-indent: 0; }
.review-image img { max-width: 100%; height: auto; }
.review + .review { border-top: 1px solid rgba(128,128,128,.35); padding-top: .6em; }
''';
  final result = ReviewEpubExporter().export(epub, reviews: selected,
    mode: selected.isEmpty ? ReviewEpubMode.disabled : ReviewEpubMode.groupedFootnotes,
    configuration: config, css: css, modified: modified,
    downloadMarker: options.marker.name,
    reviewImages: options.commentImages ? reviews.images : const {});
  warnings.addAll(result.warnings);
  if (result.warnings.isNotEmpty && !options.allowWithoutReviews) {
    throw StateError(result.warnings.join('；'));
  }
  // Counts are intentionally not reported when the exporter warned of omissions.
  return DownloadEpubResult(result.bytes, List.unmodifiable(warnings),
    result.warnings.isEmpty ? selected.where((r) => r.type == ReviewType.book).length : 0,
    result.warnings.isEmpty ? selected.where((r) => r.type == ReviewType.paragraph).length : 0);
}

/// The normal download and offline integration test share this exact source-to-export path.
Future<DownloadEpubResult> prepareDownloadEpub(Book book, Map<String, String> chapters, {
  required DownloadEpubOptions options, DownloadReviewSource? source,
  List<int>? cover, void Function(String)? onStatus,
}) async {
  options.validate();
  if (book.catalog.isEmpty || book.catalog.any((c) => chapters[c.id]?.trim().isNotEmpty != true)) {
    throw StateError('正文不完整，无法生成完整 EPUB');
  }
  var data = const DownloadReviewData();
  if (options.wantsReviews && source != null) {
    onStatus?.call('正在收录书评和段评...');
    try {
      data = await source(book, options);
    } catch (_) {
      if (!options.allowWithoutReviews) {
        throw StateError('评论来源获取失败，未生成完整评论版');
      }
    }
  }
  onStatus?.call('正在生成 EPUB3...');
  return buildDownloadEpub(book, chapters, options: options, reviews: data, cover: cover);
}
