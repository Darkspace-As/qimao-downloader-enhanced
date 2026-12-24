import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:xml/xml.dart';
import '../reviews/review.dart';
import 'book_review_images.dart';

class ReviewEpubAudit {
  const ReviewEpubAudit(this.bookRows, this.paragraphRows, this.warnings, {
    this.paragraphChapterCount = 0, this.bookTextRows = 0, this.bookRatingRows = 0,
    this.bookImageRows = 0,
  });
  final int bookRows, paragraphRows, paragraphChapterCount;
  /// Verified from both the embedded identity and the visible XHTML.
  final int bookTextRows, bookRatingRows, bookImageRows;
  int get bookUnclassifiedRows => bookRows - bookTextRows - bookRatingRows;
  final List<String> warnings;
  static ReviewEpubAudit inspect(List<int> bytes) =>
    inspectArchive(ZipDecoder().decodeBytes(bytes, verify: true));

  /// Legacy articles without recovery metadata remain countable, but their
  /// subtype is unknown. Never infer a text review from a nickname or rating.
  static Review? _bookRecord(XmlElement article) {
    final encoded = article.getAttribute('data-maofan-review');
    if (encoded == null || encoded.length > 1024 * 1024) return null;
    try {
      final raw = jsonDecode(utf8.decode(base64Decode(encoded)));
      if (raw is! Map<String, dynamic>) return null;
      final row = Review.fromJson(raw);
      return row.type == ReviewType.book ? row : null;
    } catch (_) {
      return null;
    }
  }

  static String _lineEndings(String value) =>
      value.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

  /// Reuse an already verified archive rather than decoding a second copy.
  static ReviewEpubAudit inspectArchive(Archive archive) {
    final warnings = <String>[];
    var books = 0, paragraphs = 0, paragraphChapters = 0;
    var bookTexts = 0, bookRatings = 0, bookImages = 0;
    final resources = {for (final file in archive.files) file.name: file};
    bool css(XmlElement e, String name) => (e.getAttribute('class') ?? '').split(' ').contains(name);
    bool review(XmlElement e) => e.name.local == 'article' && css(e, 'review');
    for (final file in archive.files) {
      if (file.name != 'EPUB/reviews.xhtml' && !RegExp(r'^EPUB/text/chapter-\d+\.xhtml$').hasMatch(file.name)) continue;
      final doc = XmlDocument.parse(utf8.decode(file.content));
      final elements = doc.descendants.whereType<XmlElement>().toList();
      if (file.name == 'EPUB/reviews.xhtml') {
        for (final article in elements.where((e) => review(e) &&
            !e.descendants.whereType<XmlElement>().any((v) => css(v, 'unlocated')))) {
          books++;
          for (final image in article.descendants.whereType<XmlElement>().where((e) => e.name.local == 'img')) {
            final src = image.getAttribute('src');
            final local = src != null && RegExp(r'^images/review-\d+-\d+\.(png|jpg)$').hasMatch(src);
            final asset = local ? resources['EPUB/$src'] : null;
            if (asset == null || asset.size > BookReviewImages.maxImageBytes ||
                !BookReviewImages.supportedBytes(asset.content)) {
              warnings.add('书评图片缺失或资源格式无效');
            } else {
              bookImages++;
            }
          }
          final row = _bookRecord(article);
          if (row == null) continue;
          // A review body must be a visible direct paragraph, not only
          // encoded metadata or the header, nickname, score, image or date.
          final content = article.childElements.where((e) => e.name.local == 'p');
          if (row.isRatingOnly) {
            final label = '仅评分 · ${row.evaluationLabel}（无文字正文）';
            if (content.any((e) => css(e, 'no-indent') && e.innerText == label)) bookRatings++;
          } else if (row.body?.trim().isNotEmpty == true &&
              content.any((e) => e.getAttribute('class') == null &&
                _lineEndings(e.innerText) == _lineEndings(row.body!))) {
            bookTexts++;
          }
        }
        continue;
      }
      final before = paragraphs;
      final ids = <String, XmlElement>{};
      for (final node in elements) {
        final id = node.getAttribute('id');
        if (id != null) {
          if (ids.containsKey(id)) warnings.add('章节存在重复锚点');
          ids[id] = node;
        }
      }
      for (final foot in elements.where((e) => e.name.local == 'aside' && css(e, 'review-footnote'))) {
        final id = foot.getAttribute('id');
        final backlinks = foot.childElements.where((e) => css(e, 'review-backlink')).toList();
        final back = backlinks.length == 1 ? backlinks.single.getAttribute('href') : null;
        final ref = back != null && back.startsWith('#') ? ids[back.substring(1)] : null;
        final parent = ref?.parent;
        if (id == null || ref == null || ref.name.local != 'a' || !css(ref, 'review-reference') ||
            ref.getAttribute('href') != '#$id' || parent is! XmlElement ||
            parent.name.local != 'p') {
          warnings.add('段评双向跳转不完整');
          continue;
        }
        paragraphs += foot.childElements.where(review).length;
      }
      for (final ref in elements.where((e) => css(e, 'review-reference'))) {
        final href = ref.getAttribute('href');
        if (href == null || !href.startsWith('#') || ids[href.substring(1)] == null) {
          warnings.add('段评气泡目标缺失');
        }
      }
      if (paragraphs > before) paragraphChapters++;
    }
    return ReviewEpubAudit(books, paragraphs, List.unmodifiable(warnings.toSet()),
      paragraphChapterCount: paragraphChapters, bookTextRows: bookTexts, bookRatingRows: bookRatings,
      bookImageRows: bookImages);
  }
}
