import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:xml/xml.dart';
import '../reviews/review.dart';
import 'book_review_images.dart';
import 'review_marker_audit.dart';
import 'review_photo_binding.dart';

class ReviewEpubAudit {
  const ReviewEpubAudit(this.bookRows, this.paragraphRows, this.warnings, {
    this.paragraphChapterCount = 0, this.bookTextRows = 0, this.bookRatingRows = 0,
    this.bookImageRows = 0, this.paragraphImageRows = 0,
  });
  final int bookRows, paragraphRows, paragraphChapterCount;
  /// Verified from both the embedded identity and the visible XHTML.
  final int bookTextRows, bookRatingRows, bookImageRows, paragraphImageRows;
  int get bookUnclassifiedRows => bookRows - bookTextRows - bookRatingRows;
  final List<String> warnings;
  static ReviewEpubAudit inspect(List<int> bytes) =>
    inspectArchive(ZipDecoder().decodeBytes(bytes, verify: true), releaseContents: true);

  /// Legacy articles without recovery metadata remain countable, but their
  /// subtype is unknown. Never infer a text review from a nickname or rating.
  static Review? _record(XmlElement article) {
    final encoded = article.getAttribute('data-maofan-review');
    if (encoded == null || encoded.length > 1024 * 1024) return null;
    try {
      final raw = jsonDecode(utf8.decode(base64Decode(encoded)));
      if (raw is! Map<String, dynamic>) return null;
      return Review.fromJson(raw);
    } catch (_) {
      return null;
    }
  }

  static String _lineEndings(String value) =>
      value.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

  static bool matches(XmlElement article, Review row) {
    // Ordinary exports use one line with spans. Incremental articles use
    // separate lines. Check visible labels without logging their values.
    final attribution = article.childElements.where((e) => e.name.local == 'p' &&
        (e.getAttribute('class') ?? '').split(' ').contains('review-meta'))
        .map((e) => _lineEndings(e.innerText)).toList();
    final labelsExpected = [
      if (row.nickname != null) _lineEndings('昵称：${row.nickname}'),
      if (row.likes != null) '点赞：${row.likes}',
    ];
    if (attribution.length == 1 && labelsExpected.length == 2) {
      if (attribution.single != labelsExpected.join('\u00a0\u00a0\u00a0')) return false;
    } else {
      if (attribution.length != labelsExpected.length) return false;
      for (var i = 0; i < attribution.length; i++) {
        if (attribution[i] != labelsExpected[i]) return false;
      }
    }
    final plain = article.childElements.where((e) =>
        e.name.local == 'p' && e.getAttribute('class') == null).map((e) => _lineEndings(e.innerText)).toList();
    final expected = [
      if (row.body != null) _lineEndings(row.body!),
      if (!row.isRatingOnly && row.rating != null) '评分：${row.rating}',
      if (row.time != null) _lineEndings('时间：${row.time}'),
    ];
    if (expected.length != plain.length) return false;
    for (var i = 0; i < expected.length; i++) {
      if (plain[i] != expected[i]) return false;
    }
    final labels = article.childElements.where((e) =>
        e.name.local == 'p' && e.getAttribute('class') == 'no-indent');
    return row.isRatingOnly
        ? labels.length == 1 && labels.single.innerText == '仅评分 · ${row.evaluationLabel}（无文字正文）'
        : row.body?.trim().isNotEmpty == true && labels.isEmpty;
  }

  /// Reuse an already verified archive rather than decoding a second copy.
  static ReviewEpubAudit inspectArchive(Archive archive, {
    void Function(ArchiveFile, XmlDocument, Map<String,String>)? onDocument,
    void Function(XmlDocument)? onPackage,
    bool releaseContents = false,
  }) {
    final warnings = <String>{};
    var books = 0, paragraphs = 0, paragraphChapters = 0;
    var bookTexts = 0, bookRatings = 0, bookImages = 0, noteImages = 0;
    final resources = {for (final file in archive.files) file.name: file};
    // Ordinary and incremental exports share the same local manifest rules.
    // Incremental image names also encode their content digest.
    final manifest = <String, String>{};
    final opf = resources['EPUB/package.opf'];
    if (opf != null && opf.size <= 4 * 1024 * 1024) {
      final doc = XmlDocument.parse(utf8.decode(opf.content));
      if (releaseContents) opf.clear();
      onPackage?.call(doc);
      for (final item in doc.descendants.whereType<XmlElement>().where((e) => e.name.local == 'item')) {
        final href = item.getAttribute('href'), media = item.getAttribute('media-type');
        if (href != null && media != null) {
          if (manifest.containsKey(href)) warnings.add('清单存在重复资源');
          manifest[href] = media;
        }
      }
    }
    final markers = ReviewMarkerAudit();
    final checkedImages = <String, String>{};
    bool validImage(String src, String? expected) {
      final actual = checkedImages.putIfAbsent(src, () {
        final normal = RegExp(r'^images/review-\d+-\d+\.(png|jpg)$').firstMatch(src);
        final incremental = RegExp(r'^images/rc18-([a-f0-9]{64})\.(png|jpg)$').firstMatch(src);
        if (normal == null && incremental == null) return '';
        final ext = normal?.group(1) ?? incremental!.group(2);
        final mime = ext == 'png' ? 'image/png' : 'image/jpeg';
        final asset = resources['EPUB/$src'];
        if (asset == null || asset.size > BookReviewImages.maxImageBytes || manifest[src] != mime) {
          return '';
        }
        final bytes = asset.content;
        if (releaseContents) asset.clear();
        if (!BookReviewImages.supportedBytes(bytes)) return '';
        if ((ext == 'png') != (bytes.first == 137)) return '';
        final digest = sha256.convert(bytes).toString();
        return incremental == null || digest == incremental.group(1) ? digest : '';
      });
      return actual.isNotEmpty && (expected == null || actual == expected);
    }
    bool css(XmlElement e, String name) => (e.getAttribute('class') ?? '').split(' ').contains(name);
    bool review(XmlElement e) => e.name.local == 'article' && css(e, 'review');
    int images(XmlElement article, {required bool note}) {
      if (!ReviewPhotoBinding.matches(article)) {
        warnings.add('评论图片归属或顺序不一致');
        return 0;
      }
      var count = 0, ordinal = 0;
      for (final image in article.descendants.whereType<XmlElement>().where((e) => e.name.local == 'img')) {
        final src = image.getAttribute('src') ?? '';
        ordinal++;
        final path = note && src.startsWith('../') ? src.substring(3) : src;
        final owner = RegExp(r'^images/review-(\d+)-(\d+)\.').firstMatch(path);
        if (owner != null && (article.getAttribute('id') != 'review-note-${owner[1]}' ||
            owner[2] != '$ordinal')) {
          warnings.add('评论图片归属或顺序不一致');
        } else if ((!note || src.startsWith('../')) &&
            validImage(path, image.getAttribute(ReviewPhotoBinding.digestKey))) {
          count++;
        } else {
          warnings.add(note ? '段评图片缺失或资源格式无效' : '书评图片缺失或资源格式无效');
        }
      }
      return count;
    }

    for (final file in archive.files) {
      if (file.name != 'EPUB/reviews.xhtml' && !RegExp(r'^EPUB/text/chapter-\d+\.xhtml$').hasMatch(file.name)) continue;
      final doc = XmlDocument.parse(utf8.decode(file.content));
      onDocument?.call(file, doc, manifest);
      if (releaseContents) file.clear();
      final elements = doc.descendants.whereType<XmlElement>().toList();
      if (file.name == 'EPUB/reviews.xhtml') {
        for (final article in elements.where((e) => review(e) &&
            !e.descendants.whereType<XmlElement>().any((v) => css(v, 'unlocated')))) {
          books++;
          bookImages += images(article, note: false);
          if (article.getAttribute('data-maofan-review') == null) continue;
          final row = _record(article);
          if (row == null || row.type != ReviewType.book || !matches(article, row)) {
            warnings.add('书评内容与恢复记录不一致');
          } else if (row.isRatingOnly) {
            bookRatings++;
          } else {
            bookTexts++;
          }
        }
        continue;
      }
      final before = paragraphs;
      // Exclude the generated reference (including its count and icon) when
      // resolving the original text. Legacy notes have no embedded anchor.
      final section = elements.where((e) => e.name.local == 'section' && css(e, 'chapter')).firstOrNull;
      late final body = section?.childElements.where((e) =>
          e.name.local == 'p' && e.getAttribute('class') == null).toList() ?? <XmlElement>[];
      late final index = ReviewAnchorIndex(body.map((p) => p.children
          .where((n) => n is! XmlElement || !css(n, 'review-reference'))
          .map((n) => n is XmlText ? n.value : n is XmlElement ? n.innerText : '').join()));
      final ids = <String, XmlElement>{};
      final ambiguous = <String>{};
      final linked = <XmlElement>{};
      for (final node in elements) {
        final id = node.getAttribute('id');
        if (id != null) {
          if (ids.containsKey(id)) {
            ambiguous.add(id);
            warnings.add('章节存在重复锚点');
          }
          ids[id] = node;
        }
      }
      for (final foot in elements.where((e) => e.name.local == 'aside' && css(e, 'review-footnote'))) {
        final id = foot.getAttribute('id');
        final backlinks = foot.childElements.where((e) => css(e, 'review-backlink')).toList();
        final back = backlinks.length == 1 ? backlinks.single.getAttribute('href') : null;
        final ref = back != null && back.startsWith('#') ? ids[back.substring(1)] : null;
        final parent = ref?.parent;
        if (id == null || id.isEmpty || ambiguous.contains(id) || ref == null ||
            ambiguous.contains(ref.getAttribute('id')) || ref.getAttribute('id') == '' ||
            backlinks.single.name.local != 'a' || ref.name.local != 'a' || !css(ref, 'review-reference') ||
            ref.getAttribute('href') != '#$id' || parent is! XmlElement ||
            parent.name.local != 'p') {
          warnings.add('段评双向跳转不完整');
          continue;
        }
        try {
          markers.reference(ref);
        } on StateError {
          warnings.add('段评标记图片路径或说明无效');
        }
        try {
          ReviewMarkerAudit.group(foot, ref);
        } on StateError {
          warnings.add('段评脚注标题、数量或辅助说明与内容不一致');
        }
        linked.add(ref);
        final articles = foot.childElements.where(review);
        if (articles.isEmpty) warnings.add('段评脚注缺少评论');
        for (final article in articles) {
          if (article.getAttribute('data-maofan-review') != null) {
            final row = _record(article);
            if (row == null || row.type != ReviewType.paragraph || row.anchor == null || !matches(article, row)) {
              warnings.add('段评内容与恢复记录不一致');
              continue;
            }
            final position = row.anchor!.locate(index).index;
            if (position == null || !identical(body[position], parent)) {
              warnings.add('段评气泡与原文定位不一致');
              continue;
            }
          }
          noteImages += images(article, note: true);
          paragraphs++;
        }
      }
      for (final ref in elements.where((e) => css(e, 'review-reference'))) {
        if (!linked.contains(ref)) {
          warnings.add('段评气泡目标缺失');
        }
      }
      if (paragraphs > before) paragraphChapters++;
    }
    for (final href in markers.missing.toList()) {
      final asset = resources['EPUB/$href'];
      if (asset == null || asset.size > 256 * 1024) {
        warnings.add('段评标记图片缺失或超限');
        continue;
      }
      try {
        markers.asset(href, manifest[href], asset.content);
      } on StateError {
        warnings.add('段评标记图片与清单或数字不符');
      } finally {
        if (releaseContents) asset.clear();
      }
    }
    return ReviewEpubAudit(books, paragraphs, List.unmodifiable(warnings),
      paragraphChapterCount: paragraphChapters, bookTextRows: bookTexts, bookRatingRows: bookRatings,
      bookImageRows: bookImages, paragraphImageRows: noteImages);
  }
}
