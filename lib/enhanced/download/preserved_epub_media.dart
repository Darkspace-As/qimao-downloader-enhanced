import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:xml/xml.dart';

import '../epub3_exporter.dart';
import '../epub_zip.dart';
import '../reviews/review.dart';
import 'book_review_images.dart';
import 'review_epub_audit.dart';

/// Physical images recovered from a verified app EPUB. Keys survive object
/// reconstruction and changes in chapter numbering, but never a changed row.
class PreservedEpubMedia {
  const PreservedEpubMedia._(this.reviews, this.chapters, this.cover);
  static const empty = PreservedEpubMedia._({}, {}, null);
  static const maxBytes = 64 * 1024 * 1024;
  static const maxReferences = 10000;
  static const maxAssetBytes = 8 * 1024 * 1024;
  final Map<String, List<EpubIllustration>> reviews;
  final Map<String, List<EpubIllustration>> chapters;
  final EpubIllustration? cover;

  static String owner(Review row) =>
      sha256.convert(utf8.encode(jsonEncode(row.toJson()))).toString();
  int get reviewCount => reviews.values.fold(0, (v, list) => v + list.length);
  int get chapterCount => chapters.values.fold(0, (v, list) => v + list.length);
  bool get isEmpty => reviews.isEmpty && chapters.isEmpty && cover == null;

  factory PreservedEpubMedia.checked(
    Map<String, List<EpubIllustration>> reviews,
    Map<String, List<EpubIllustration>> chapters,
    EpubIllustration? cover,
  ) {
    var bytes = 0, count = 0;
    void check(EpubIllustration image, {bool review = false}) {
      bytes += image.byteLength;
      if (++count > maxReferences ||
          bytes > maxBytes ||
          image.byteLength >
              (review ? BookReviewImages.maxImageBytes : maxAssetBytes) ||
          (image.storage == null && !BookReviewImages.supportedBytes(image.bytes)) ||
          (image.width == null) != (image.height == null) ||
          (image.width ?? 1) <= 0 ||
          (image.height ?? 1) <= 0 ||
          image.alt.length > 4096) {
        throw StateError('原图格式或容量不支持普通补评，请保留原书并使用大容量处理');
      }
    }

    for (final list in reviews.values) {
      if (list.isEmpty || list.length > 20) throw StateError('原评论配图数量异常');
      for (final image in list) {
        check(image, review: true);
      }
    }
    if (bytes > 50 * 1024 * 1024) throw StateError('原评论配图超过普通补评容量');
    for (final list in chapters.values) {
      for (final image in list) {
        check(image);
      }
    }
    if (cover != null) check(cover);
    Map<String, List<EpubIllustration>> freeze(
      Map<String, List<EpubIllustration>> values,
    ) => Map.unmodifiable(
      values.map(
        (key, value) =>
            MapEntry(key, List<EpubIllustration>.unmodifiable(value)),
      ),
    );
    return PreservedEpubMedia._(freeze(reviews), freeze(chapters), cover);
  }

  PreservedEpubMedia subset(Iterable<Review> rows, Set<String> chapterIds) {
    if (isEmpty) return this;
    final owners = rows.map(owner).toSet();
    return PreservedEpubMedia._(
      Map.unmodifiable(
        Map.fromEntries(reviews.entries.where((e) => owners.contains(e.key))),
      ),
      Map.unmodifiable(
        Map.fromEntries(
          chapters.entries.where((e) => chapterIds.contains(e.key)),
        ),
      ),
      cover,
    );
  }

  Map<Review, List<EpubIllustration>> bind(
    Iterable<Review> rows,
    Iterable<String> chapterIds,
  ) {
    if (isEmpty) return const {};
    final ids = chapterIds.toSet();
    final result = <Review, List<EpubIllustration>>{};
    if (reviews.isNotEmpty) {
      for (final row in rows) {
        final images = reviews[owner(row)];
        if (images != null) result[row] = images;
      }
    }
    if (result.length != reviews.length || !ids.containsAll(chapters.keys)) {
      throw StateError('原图缺少对应的评论或章节，取消补评');
    }
    return result;
  }

  void verifyIn(PreservedEpubMedia output) {
    bool same(EpubIllustration a, EpubIllustration b) =>
        identical(a, b) ||
        a.alt == b.alt &&
            a.width == b.width &&
            a.height == b.height &&
            a.byteLength == b.byteLength &&
            (a.storage?.digest ?? sha256.convert(a.bytes).toString()) ==
                (b.storage?.digest ?? sha256.convert(b.bytes).toString());
    void verify(
      Map<String, List<EpubIllustration>> expected,
      Map<String, List<EpubIllustration>> actual,
    ) {
      for (final entry in expected.entries) {
        final found = actual[entry.key];
        if (found == null || found.length != entry.value.length) {
          throw StateError('补评副本原图数量或归属变化');
        }
        for (var i = 0; i < found.length; i++) {
          if (!same(entry.value[i], found[i])) throw StateError('补评副本原图或顺序变化');
        }
      }
    }

    verify(reviews, output.reviews);
    verify(chapters, output.chapters);
    if (cover != null &&
        (output.cover == null || !same(cover!, output.cover!))) {
      throw StateError('补评副本封面变化');
    }
  }
}

/// Accept only paths emitted by the ordinary and incremental exporters.
/// Do not follow file URLs or guess ownership from a filename alone.
class EpubMediaReader {
  EpubMediaReader(this.files, {required this.data, this.reuse = PreservedEpubMedia.empty, this.expectedPhotos = const {}});
  // Hints never replace reading the serialized bytes and comparing digests.
  final Map<String, List<EpubIllustration>> expectedPhotos;
  final EpubData data;
  final PreservedEpubMedia reuse;
  final Map<String, ArchiveFile> files;
  final _pixels = PhotoBuffer();
  final _reviews = <String, List<EpubIllustration>>{};
  final _chapters = <String, List<EpubIllustration>>{};
  final _used = <String>{};
  final _cache = <String, EpubIllustration>{};
  EpubIllustration? _cover;
  int _bytes = 0, _count = 0;

  EpubIllustration _read(
    String href,
    Map<String, String> manifest, {
    String alt = '',
    int? width,
    int? height,
    EpubIllustration? prior,
    ReviewDocumentChecks? checks,
  }) {
    final file = files['EPUB/$href'];
    final png = href.endsWith('.png');
    if (file == null ||
        file.size > PreservedEpubMedia.maxAssetBytes ||
        manifest[href] != (png ? 'image/png' : 'image/jpeg') ||
        ++_count > PreservedEpubMedia.maxReferences ||
        (_bytes += file.size) > PreservedEpubMedia.maxBytes) {
      throw StateError('原书图片资源缺失、清单不匹配或容量超限');
    }
    _used.add(href);
    final image = _cache
        .putIfAbsent(href, () {
          final bytes = _pixels.verifiedImage(file);
          if (!BookReviewImages.supportedBytes(bytes) ||
              png != (bytes.first == 137)) {
            throw StateError('原书图片类型与内容不一致');
          }
          if (prior != null) {
            final digest = prior.storage?.digest ?? sha256.convert(prior.bytes).toString();
            if (prior.byteLength != bytes.length ||
                digest != (checks?.digest(file, bytes) ?? sha256.convert(bytes).toString())) {
              throw StateError('成品图片与预期内容不一致');
            }
            return prior;
          }
          final ref = data.retainPhoto(file, bytes, digest: checks?.digest(file, bytes));
          if (ref != null) return EpubIllustration.stored(ref, alt: alt, width: width, height: height);
          return EpubIllustration(
            bytes: bytes,
            alt: alt,
            width: width,
            height: height,
          );
        })
        .withMetadata(alt, width, height);
    // At this point the backing file offset or independent illustration has
    // been retained. Do not pin every review photo until the chapter ends.
    checks?.releaseVerified(file,png:png);
    return image;
  }

  void article(XmlElement article, Review row, Map<String, String> manifest, ReviewDocumentChecks checks) {
    final images = <EpubIllustration>[];
    late final owner = PreservedEpubMedia.owner(row);
    late final existing = reuse.reviews[owner] ?? expectedPhotos[owner];
    final prefix = row.type == ReviewType.paragraph ? '../' : '';
    for (final element in article.descendants.whereType<XmlElement>().where(
      (e) => e.name.local == 'img',
    )) {
      final src = element.getAttribute('src') ?? '';
      if (!src.startsWith(prefix)) throw StateError('原评论图片相对路径无效');
      final path = src.substring(prefix.length);
      final match = RegExp(
        r'^images/review-(\d+)-(\d+)\.(png|jpg)$',
      ).firstMatch(path);
      if (match != null) {
        if (article.getAttribute('id') != 'review-note-${match[1]}' ||
            match[2] != '${images.length + 1}') {
          throw StateError('原评论图片顺序或归属不一致');
        }
      } else if (!RegExp(
        r'^images/rc18-[a-f0-9]{64}\.(png|jpg)$',
      ).hasMatch(path)) {
        throw StateError('不支持的原评论图片路径');
      }
      images.add(
        _read(
          path,
          manifest,
          alt: element.getAttribute('alt') ?? '',
          prior: existing?.elementAtOrNull(images.length),
          checks: checks,
        ),
      );
    }
    if (images.isNotEmpty) _reviews[owner] = images;
  }

  void chapter(
    XmlDocument document,
    int number,
    String id,
    Map<String, String> manifest,
  ) {
    final images = <EpubIllustration>[];
    for (final figure in document.findAllElements('figure')) {
      if (figure.getAttribute('class') != 'illustration' ||
          figure.parentElement?.getAttribute('class') != 'chapter' ||
          figure.childElements.length != 1) {
        throw StateError('正文插图结构无法还原');
      }
      final img = figure.childElements.single;
      final src = img.getAttribute('src');
      final base = '../images/illustration-$number-${images.length + 1}';
      if (img.name.local != 'img' ||
          (src != '$base.png' && src != '$base.jpg')) {
        throw StateError('正文插图归属或顺序不一致');
      }
      int? dimension(String name) {
        final value = img.getAttribute(name);
        if (value == null) return null;
        return int.tryParse(value) ?? (throw StateError('正文插图尺寸无效'));
      }

      final href = src!.substring(3);
      images.add(
        _read(
          href,
          manifest,
          alt: img.getAttribute('alt') ?? '',
          prior: reuse.chapters[id]?.elementAtOrNull(images.length),
          width: dimension('width'),
          height: dimension('height'),
        ),
      );
      // Canonical illustration paths belong to one chapter and ordinal.
      // The retained object has its own bytes or a digest-checked slice.
      files['EPUB/$href']!.clear();
    }
    if (images.isNotEmpty) _chapters[id] = images;
  }

  PreservedEpubMedia finish(Map<String, String> manifest) {
    final paths = {
      for (final href in manifest.keys) if (href.startsWith('images/')) href,
      for (final path in files.keys)
        if (path.startsWith('EPUB/images/')) path.substring(5),
    };
    for (final href in paths) {
      if (href == 'images/cover.png' || href == 'images/cover.jpg') {
        if (_cover != null) throw StateError('原书封面身份不唯一');
        _cover = _read(href, manifest, prior: reuse.cover);
      } else if ((href.startsWith('images/illustration-') ||
              href.startsWith('images/review-') ||
              href.startsWith('images/rc18-')) &&
          !_used.contains(href)) {
        throw StateError('原书存在无法还原归属的图片');
      }
    }
    return PreservedEpubMedia.checked(_reviews, _chapters, _cover);
  }
}
