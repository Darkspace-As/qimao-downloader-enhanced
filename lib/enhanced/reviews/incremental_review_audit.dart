import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:xml/xml.dart';

import '../download/book_review_images.dart';
import '../download/review_epub_audit.dart';
import '../download/review_photo_binding.dart';
import '../download/epub_package_index.dart';
import '../download/review_marker_audit.dart';
import 'bounded_epub_zip.dart';
import 'review.dart';

/// Inspect the serialized ZIP, one chapter or one image at a time. Only the
/// manifest, reference paths and counters survive a chapter boundary.
class IncrementalReviewAudit {
  int bookTexts = 0, ratings = 0, paragraphs = 0, legacy = 0;
  int bookImages = 0, paragraphImages = 0;
  int get total => bookTexts + ratings + paragraphs + legacy;
  final _markers = ReviewMarkerAudit();
  final _references = <String>{};
  final _expectedHashes = <String, String>{};
  final _actualHashes = <String, String>{};
  final _photo = RegExp(
    r'^EPUB/images/(?:review-(\d+)-(\d+)|rc18-([a-f0-9]{64}))\.(png|jpg)$',
  );

  Map<String, int> get metrics => {
    'rc17BookTexts': bookTexts,
    'rc17Ratings': ratings,
    'rc17ParagraphRows': paragraphs,
    'rc17Legacy': legacy,
    'rc17BookImages': bookImages,
    'rc17ParagraphImages': paragraphImages,
  };

  static bool _has(XmlElement e, String value) =>
      (e.getAttribute('class') ?? '').split(' ').contains(value);

  void _inspect(XmlDocument doc, String bookId, String? chapterId) {
    final ids = <String, XmlElement>{};
    final refs = <XmlElement>{};
    final linked = <XmlElement>{};
    final locations = <XmlElement, int>{};
    final texts = <String>[];
    for (final e in doc.descendants.whereType<XmlElement>()) {
      final id = e.getAttribute('id');
      if (id != null) {
        if (id.isEmpty || ids.containsKey(id)) throw StateError('成品锚点重复或为空');
        ids[id] = e;
      }
      if (_has(e, 'review-reference')) {
        _markers.reference(e);
        refs.add(e);
      }
      if (e.name.local == 'p' &&
          e.getAttribute('class') == null &&
          e.parentElement?.getAttribute('class') == 'chapter') {
        locations[e] = texts.length;
        texts.add(
          e.children
              .where((n) => n is! XmlElement || !_has(n, 'review-reference'))
              .map(
                (n) => n is XmlText
                    ? n.value
                    : n is XmlElement
                    ? n.innerText
                    : '',
              )
              .join(),
        );
      }
    }
    late final index = ReviewAnchorIndex(texts);
    final groupLocations = <XmlElement, int>{};
    for (final article
        in doc.findAllElements('article').where((e) => _has(e, 'review'))) {
      final raw = article.getAttribute('data-maofan-review');
      if (!ReviewPhotoBinding.matches(article)) {
        throw StateError('评论图片归属或顺序不一致');
      }
      if (raw == null) {
        legacy++;
        continue;
      }
      if (raw.length > 512 * 1024) throw StateError('成品评论元数据超限');
      final row = Review.fromJson(
        jsonDecode(utf8.decode(base64Decode(raw))) as Map<String, dynamic>,
      );
      if (row.bookId != bookId ||
          row.chapterId != chapterId ||
          !ReviewEpubAudit.matches(article, row)) {
        throw StateError('成品评价身份、正文或评分不匹配');
      }
      if (chapterId == null) {
        if (row.type != ReviewType.book) throw StateError('书评类型不符');
        if (row.isRatingOnly) {
          ratings++;
        } else {
          bookTexts++;
        }
      } else {
        final foot = article.parentElement;
        final located = row.anchor?.locate(index).index;
        if (row.type != ReviewType.paragraph ||
            located == null ||
            foot == null ||
            foot.name.local != 'aside' ||
            !_has(foot, 'review-footnote') ||
            foot.getAttribute('id') == null) {
          throw StateError('段评定位或脚注不完整');
        }
        final groupIndex = groupLocations.putIfAbsent(foot, () {
          final backs = foot.childElements.where(
            (e) => _has(e, 'review-backlink'),
          );
          final href = backs.length == 1 && backs.single.name.local == 'a'
              ? backs.single.getAttribute('href')
              : null;
          final ref = href != null && href.startsWith('#')
              ? ids[href.substring(1)]
              : null;
          if (ref == null ||
              ref.name.local != 'a' ||
              !refs.contains(ref) ||
              ref.getAttribute('href') != '#${foot.getAttribute('id')}' ||
              !linked.add(ref)) {
            throw StateError('成品段评双向链接不一致');
          }
          ReviewMarkerAudit.group(foot, ref);
          return locations[ref.parentElement] ?? -1;
        });
        if (groupIndex != located) throw StateError('成品段评入口与原文位置不符');
        paragraphs++;
      }
      var position = 0;
      for (final img in article.findAllElements('img')) {
        final src = img.getAttribute('src') ?? '';
        final prefix = chapterId == null ? '' : '../';
        if (!src.startsWith(prefix)) throw StateError('评论图片相对路径不符');
        final path = 'EPUB/${src.substring(prefix.length)}';
        final match = _photo.firstMatch(path);
        if (++position > 20 ||
            match == null ||
            match[1] != null &&
                (article.getAttribute('id') != 'review-note-${match[1]}' ||
                    match[2] != '$position')) {
          throw StateError('成品评论配图归属或顺序不一致');
        }
        _references.add(path);
        final digest = img.getAttribute(ReviewPhotoBinding.digestKey);
        if (digest != null &&
            _expectedHashes.putIfAbsent(path, () => digest) != digest) {
          throw StateError('同一图片存在不同摘要');
        }
        if (chapterId == null) {
          bookImages++;
        } else {
          paragraphImages++;
        }
      }
    }
    // Metadata-free legacy groups can be retained but cannot be classified.
    for (final ref in refs.difference(linked)) {
      final href = ref.getAttribute('href') ?? '';
      final foot = href.startsWith('#') ? ids[href.substring(1)] : null;
      if (foot == null ||
          !_has(foot, 'review-footnote') ||
          !foot.childElements.any(
            (e) =>
                _has(e, 'review-backlink') &&
                e.getAttribute('href') == '#${ref.getAttribute('id')}',
          ) ||
          !foot.childElements.any(
            (e) =>
                _has(e, 'review') &&
                e.getAttribute('data-maofan-review') == null,
          )) {
        throw StateError('成品存在无效段评入口');
      }
    }
  }

  Future<void> verify(
    BoundedEpubZip zip,
    String bookId,
    Map<String, String> chapterIds,
    Map<String, String> expectedXml,
    int limit,
    void Function() check, {
    void Function(int, int)? onChapterChecked,
  }) async {
    final opf = await zip.bytes(
      zip.require('EPUB/package.opf'),
      limit: 4 * 1024 * 1024,
    );
    final index = EpubPackageIndex.parse(utf8.decode(opf));
    if (index.identifier != bookId) throw StateError('成品书籍身份不匹配');
    index.verifyContents(
      chapterIds.length,
      zip.entries.any((e) => e.name == 'EPUB/reviews.xhtml'),
    );
    final nav = await zip.bytes(zip.require('EPUB/nav.xhtml'), limit: limit);
    index.verifyNavigation(utf8.decode(nav));
    String? media(String path) =>
        path.startsWith('EPUB/') ? index.media[path.substring(5)] : null;
    var checked = 0;
    for (final e in zip.entries) {
      check();
      final name = e.name;
      final photo = _photo.firstMatch(name);
      if (name == 'mimetype') {
        if (utf8.decode(await zip.bytes(e)) != 'application/epub+zip') {
          throw StateError('EPUB 格式标识无效');
        }
      } else if (name.startsWith('EPUB/images/') &&
          ReviewMarkerAudit.isMarker(name.substring(5))) {
        _markers.asset(
          name.substring(5),
          media(name),
          await zip.bytes(e, limit: 256 * 1024),
        );
      } else if (photo != null) {
        final bytes = await zip.bytes(e, limit: BookReviewImages.maxImageBytes);
        final png = photo[4] == 'png';
        final hash = sha256.convert(bytes).toString();
        if (!BookReviewImages.supportedBytes(bytes) ||
            png != (bytes.first == 137) ||
            media(name) != (png ? 'image/png' : 'image/jpeg') ||
            photo[3] != null && hash != photo[3]) {
          throw StateError('成品配图清单、类型或摘要不一致');
        }
        _actualHashes[name] = hash;
      } else if (chapterIds.containsKey(name) ||
          name == 'EPUB/reviews.xhtml' ||
          name == 'EPUB/nav.xhtml' ||
          expectedXml.containsKey(name)) {
        final bytes = name == 'EPUB/package.opf'
            ? opf
            : name == 'EPUB/nav.xhtml'
            ? nav
            : await zip.bytes(e, limit: limit);
        if (expectedXml.containsKey(name) &&
            sha256.convert(bytes).toString() != expectedXml[name]) {
          throw StateError('成品文档摘要不匹配');
        }
        if (chapterIds.containsKey(name) || name == 'EPUB/reviews.xhtml') {
          if (media(name) != 'application/xhtml+xml') {
            throw StateError('成品章节清单不匹配');
          }
          _inspect(
            XmlDocument.parse(utf8.decode(bytes)),
            bookId,
            chapterIds[name],
          );
          if (chapterIds.containsKey(name)) {
            onChapterChecked?.call(++checked, chapterIds.length);
          }
        }
      } else if (name != 'EPUB/package.opf') {
        await zip.read(e).drain<void>();
      }
    }
    if (_markers.missing.isNotEmpty) throw StateError('成品脚注缺少气泡图片');
    if (_expectedHashes.entries.any((e) => _actualHashes[e.key] != e.value)) {
      throw StateError('评论图片内容与收录记录不一致');
    }
    if (!_references.every(_actualHashes.containsKey) ||
        legacy == 0 && !_references.containsAll(_actualHashes.keys)) {
      throw StateError('成品评论图片缺失或无法确定归属');
    }
  }
}
