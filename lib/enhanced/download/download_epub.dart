// SSLA v1.0 or later; non-commercial.
import 'dart:typed_data';
import 'dart:convert';
import 'package:crypto/crypto.dart';

import '../../models/book.dart';
import '../epub_zip.dart';
import '../reviews/review.dart';
import 'review_diagnostics.dart';
import 'review_epub_audit.dart';
import 'epub_review_recovery.dart';
import 'epub_documents.dart';
import 'preserved_epub_media.dart';
export 'preserved_epub_media.dart' show PreservedEpubMedia;
import 'paragraph_collection_plan.dart';
import '../reviews/review_exporter.dart';
import '../reviews/review_epub_exporter.dart';
export '../epub_title_page.dart';
export '../reviews/review_exporter.dart' show ReviewSort;

enum UnvolumedBookMode { body, byChapters, byCharacters, flat }

enum DownloadEpubLayout { sample, compact, loose, custom }
enum DownloadReviewMarker { bubble, topRight, bottomRight, number, text, customImage }

enum ParagraphCountMode { exported, source }

class DownloadEpubOptions {
  const DownloadEpubOptions({
    this.layout = DownloadEpubLayout.sample,
    this.marker = DownloadReviewMarker.bubble,
    this.paragraphCountMode = ParagraphCountMode.exported,
    this.bookReviews = true, this.paragraphReviews = true,
    this.cover = true, this.commentImages = true,
    this.allowWithoutReviews = false, this.authorizedOnlineReviews = false,
    this.bookReviewLimit = 20, this.paragraphReviewLimit = 3,
    this.sort = ReviewSort.hot,
    this.collectionPlan,
    this.continuousRequests = 0,
    this.continuousStrategy = ParagraphCollectionStrategy.coverage,
    this.continuousExportPartial = true,
    this.customTypography = const EpubConfiguration(paragraphSpacing: .6),
    this.markerColor = '#9a9a9a', this.markerScale = 1,
    this.customMarkerBase64, this.illustrations = true,
    this.titlePage = const EpubTitlePageOptions(),
    this.preserveVolumes = true,
    this.unvolumedMode = UnvolumedBookMode.body, this.chaptersPerVolume = 100, this.charactersPerVolume = 200000,
  });
  final DownloadEpubLayout layout;
  final DownloadReviewMarker marker;
  final ParagraphCountMode paragraphCountMode;
  final bool bookReviews, paragraphReviews, cover, commentImages, allowWithoutReviews;
  /// Explicit per-task permission; never serialized into saved defaults.
  final bool authorizedOnlineReviews;
  final int bookReviewLimit, paragraphReviewLimit;
  final ReviewSort sort;
  final ParagraphCollectionPlan? collectionPlan;
  /// Explicit total task budget, not a per-batch reset. Zero keeps legacy mode.
  final int continuousRequests;
  final ParagraphCollectionStrategy continuousStrategy;
  final bool continuousExportPartial;
  final EpubConfiguration customTypography;
  final String markerColor;
  final double markerScale;
  final String? customMarkerBase64;
  final bool illustrations, preserveVolumes;
  final UnvolumedBookMode unvolumedMode;
  final int chaptersPerVolume, charactersPerVolume;
  final EpubTitlePageOptions titlePage;
  bool get needsCover => cover || (titlePage.enabled && titlePage.showCover);
  List<int>? get customMarkerBytes => customMarkerBase64 == null ? null : base64Decode(customMarkerBase64!);
  void validate() {
    if (!const [0,100,500,1000].contains(continuousRequests)) throw ArgumentError('连续采集总额度无效');
    if (chaptersPerVolume < 1 || chaptersPerVolume > 1000 ||
        charactersPerVolume < 1000 || charactersPerVolume > 5000000) {
      throw ArgumentError('自动分卷范围无效');
    }
    if (bookReviewLimit < 1 || bookReviewLimit > 100 || paragraphReviewLimit < 1 || paragraphReviewLimit > 20) {
      throw ArgumentError('评论数量超出范围');
    }
    customTypography.validate();
    titlePage.validate();
    if (markerColor.length != 7 || !RegExp(r'^#[0-9a-fA-F]{6}').hasMatch(markerColor) || !markerScale.isFinite || markerScale < .6 || markerScale > 1.8) {
      throw ArgumentError('无效气泡颜色或大小');
    }
    if (customMarkerBase64 != null) {
      if (customMarkerBase64!.length > 350000) throw ArgumentError('自定义 PNG 超出 256 KiB');
      final bytes = customMarkerBytes!;
      const png = [137, 80, 78, 71, 13, 10, 26, 10];
      if (bytes.length < 33 || bytes.length > 256 * 1024 ||
          List.generate(8, (i) => bytes[i] != png[i]).any((v) => v) ||
          String.fromCharCodes(bytes.sublist(12, 16)) != 'IHDR') {
        throw ArgumentError('自定义图标必须为 PNG');
      }
      final header = ByteData.sublistView(Uint8List.fromList(bytes));
      final w = header.getUint32(16), h = header.getUint32(20);
      if (w < 1 || h < 1 || w > 512 || h > 512) throw ArgumentError('PNG 尺寸必须在 1–512 像素');
    }
    if (marker == DownloadReviewMarker.customImage && customMarkerBase64 == null) {
      throw ArgumentError('请选择自定义 PNG 图标');
    }
  }
  bool get wantsReviews => bookReviews || paragraphReviews;
  EpubConfiguration get typography => switch (layout) {
    DownloadEpubLayout.sample => const EpubConfiguration(paragraphSpacing: .6),
    DownloadEpubLayout.compact => EpubConfiguration.compact,
    DownloadEpubLayout.loose => EpubConfiguration.loose,
    DownloadEpubLayout.custom => customTypography,
  };

  /// Load a per-book override from the native metadata store, never another book.
  DownloadEpubOptions withBookTags(String bookId, String? encoded) {
    final json = toJson();
    final title = Map<String, dynamic>.from(titlePage.toJson());
    title['tagBookId'] = encoded == null ? null : bookId;
    title['selectedTags'] = encoded == null ? <String>[] : jsonDecode(encoded);
    json['titlePage'] = title;
    return DownloadEpubOptions.fromJson(json, allowWithoutReviews: allowWithoutReviews, authorizedOnlineReviews: authorizedOnlineReviews);
  }

  /// Apply an explicitly confirmed per-task budget without losing consent or layout.
  DownloadEpubOptions withContinuousBudget(int budget) => DownloadEpubOptions.fromJson(
    {...toJson(),'continuousRequests':budget},allowWithoutReviews:allowWithoutReviews,
    authorizedOnlineReviews:authorizedOnlineReviews,collectionPlan:collectionPlan);

  String? bookTagsJson(String bookId) => titlePage.tagBookId == bookId
    ? jsonEncode(titlePage.selectedTags) : null;

  Map<String, dynamic> toJson() => {
    'version': 1, 'layout': layout.name, 'marker': marker.name,
    'paragraphCountMode': paragraphCountMode.name,
    'bookReviews': bookReviews, 'paragraphReviews': paragraphReviews,
    'cover': cover, 'commentImages': commentImages, 'illustrations': illustrations, 'preserveVolumes': preserveVolumes,
    'unvolumedMode': unvolumedMode.name, 'chaptersPerVolume': chaptersPerVolume, 'charactersPerVolume': charactersPerVolume,
    'bookReviewLimit': bookReviewLimit, 'paragraphReviewLimit': paragraphReviewLimit,
    'continuousRequests': continuousRequests,
    'continuousStrategy':continuousStrategy.name,'continuousExportPartial':continuousExportPartial,
    'sort': sort.name, 'customTypography': customTypography.toJson(),
    'markerColor': markerColor, 'markerScale': markerScale,
    'customMarkerBase64': customMarkerBase64, 'titlePage': titlePage.toJson(),
    // Per-download consent is intentionally not persisted.
  };

  factory DownloadEpubOptions.fromJson(Map<String, dynamic> json, {bool allowWithoutReviews = false, bool authorizedOnlineReviews = false,
      ParagraphCollectionPlan? collectionPlan}) {
    if (json['version'] != 1) throw const FormatException('Unknown EPUB options version');
    final defaults = const DownloadEpubOptions().toJson();
    T read<T>(String key) => (json.containsKey(key) ? json[key] : defaults[key]) as T;
    final value = DownloadEpubOptions(
      layout: DownloadEpubLayout.values.byName(read<String>('layout')),
      marker: DownloadReviewMarker.values.byName(read<String>('marker')),
      paragraphCountMode: ParagraphCountMode.values.byName(read<String>('paragraphCountMode')),
      bookReviews: read<bool>('bookReviews'), paragraphReviews: read<bool>('paragraphReviews'),
      cover: read<bool>('cover'), commentImages: read<bool>('commentImages'),
      illustrations: read<bool>('illustrations'), preserveVolumes: read<bool>('preserveVolumes'),
      unvolumedMode: UnvolumedBookMode.values.byName(read<String>('unvolumedMode')),
      chaptersPerVolume: read<int>('chaptersPerVolume'), charactersPerVolume: read<int>('charactersPerVolume'),
      bookReviewLimit: read<int>('bookReviewLimit'), paragraphReviewLimit: read<int>('paragraphReviewLimit'),
      sort: ReviewSort.values.byName(read<String>('sort')),
      customTypography: EpubConfiguration.fromJson(read<Map<String, dynamic>>('customTypography')),
      markerColor: read<String>('markerColor'), markerScale: read<num>('markerScale').toDouble(),
      customMarkerBase64: read<String?>('customMarkerBase64'),
      titlePage: EpubTitlePageOptions.fromJson(read<Map<String, dynamic>>('titlePage')),
      allowWithoutReviews: allowWithoutReviews, authorizedOnlineReviews: authorizedOnlineReviews,
      collectionPlan: collectionPlan, continuousRequests: read<int>('continuousRequests'),
      continuousStrategy:ParagraphCollectionStrategy.values.byName(read<String>('continuousStrategy')),
      continuousExportPartial:read<bool>('continuousExportPartial'));
    value.validate();
    return value;
  }
}

/// An authorized source must explicitly report whether each requested class
/// was obtained completely. An empty complete result differs from unavailable.
class DownloadReviewData {
  const DownloadReviewData({
    this.reviews = const [], this.bookComplete = false,
    this.paragraphSourceCounts = const {},
    this.paragraphComplete = false, this.images = const {}, this.evaluationFields = const {}, this.sourceWarnings = const [],
  });
  DownloadReviewData withImages(ReviewPhotos photos) => DownloadReviewData(
    reviews:reviews,images:photos,bookComplete:bookComplete,paragraphComplete:paragraphComplete,
    paragraphSourceCounts:paragraphSourceCounts,evaluationFields:evaluationFields,sourceWarnings:sourceWarnings);
  final List<Review> reviews;
  /// Verified source count by chapter, original anchor index and text hash.
  final Map<(String, int, String), int> paragraphSourceCounts;
  /// Keys are the same Review instances as the reviews list; bytes are local, authorized assets.
  final Map<Review, List<EpubIllustration>> images;
  final bool bookComplete, paragraphComplete;
  final Map<String, String> evaluationFields;
  final List<String> sourceWarnings;
}

typedef DownloadReviewSource = Future<DownloadReviewData> Function(
  Book book, DownloadEpubOptions options);
typedef DownloadContextReviewSource = Future<DownloadReviewData> Function(
  Book book, Map<String, String> chapters, DownloadEpubOptions options, void Function(String)? onStatus);

class DownloadEpubResult {
  DownloadEpubResult.output(this.data, this.warnings, this.bookReviewCount, this.paragraphReviewCount,
    {this.paragraphChapterCount, this.bookTextCount, this.bookRatingOnlyCount, this.bookImageCount, this.paragraphImageCount});
  DownloadEpubResult(Uint8List bytes, this.warnings, this.bookReviewCount, this.paragraphReviewCount,
    {this.paragraphChapterCount, this.bookTextCount, this.bookRatingOnlyCount, this.bookImageCount, this.paragraphImageCount})
    : data = MemoryEpub(bytes);
  final EpubData data;
  Uint8List get bytes => data.bytes;
  int get length => data.length;
  final List<String> warnings;
  final int bookReviewCount, paragraphReviewCount;
  /// Null for legacy/other export paths without subtype evidence.
  final int? bookTextCount, bookRatingOnlyCount, bookImageCount, paragraphImageCount;
  Map<String, Object?> get bookWriteMetrics => {
    'writtenBook': bookReviewCount,
    if (paragraphImageCount != null) 'writtenParagraphImages': paragraphImageCount,
    if (bookImageCount != null) 'writtenBookImages': bookImageCount,
    if (bookTextCount != null) 'writtenBookText': bookTextCount,
    if (bookRatingOnlyCount != null) 'writtenBookRatings': bookRatingOnlyCount,
    if (bookTextCount != null && bookRatingOnlyCount != null)
      'writtenBookUnclassified': bookReviewCount - bookTextCount! - bookRatingOnlyCount!,
  };
  DownloadEpubResult withWarnings(Iterable<String> values) => DownloadEpubResult.output(
    data, List.unmodifiable(values), bookReviewCount, paragraphReviewCount,
    paragraphChapterCount: paragraphChapterCount, bookTextCount: bookTextCount,
    bookRatingOnlyCount: bookRatingOnlyCount, bookImageCount: bookImageCount, paragraphImageCount: paragraphImageCount);
  /// Chapters with at least one actually written, linked paragraph review.
  /// Not a measure of source completeness.
  final int? paragraphChapterCount;
}

/// Preserve genuine volumes. For entirely unvolumed books, synthesize navigation
/// groups only; never split a chapter or change the original chapter order.
List<String?> downloadVolumeLabels(Book book, Map<String, String> chapters, DownloadEpubOptions options) {
  final original = book.catalog.map((c) => c.volume).toList();
  if (original.any((v) => v?.trim().isNotEmpty == true)) return original;
  if (!options.preserveVolumes || options.unvolumedMode == UnvolumedBookMode.flat) return original;
  if (options.unvolumedMode == UnvolumedBookMode.body) {
    return List.filled(book.catalog.length, '正文');
  }
  var volume = 1, count = 0, units = 0;
  final result = <String>[];
  final whitespace = RegExp(r'\s+');
  for (final chapter in book.catalog) {
    var size = 0;
    if (options.unvolumedMode == UnvolumedBookMode.byCharacters) {
      // Count code points, including supplementary characters, without
      // making a second copy of a large chapter with its spaces removed.
      final text = chapters[chapter.id] ?? '';
      size = text.runes.length;
      for (final match in whitespace.allMatches(text)) {
        size -= match.end - match.start;
      }
    }
    final split = count > 0 && (options.unvolumedMode == UnvolumedBookMode.byChapters
      ? count >= options.chaptersPerVolume : units + size > options.charactersPerVolume);
    if (split) { volume++; count = 0; units = 0; }
    result.add('第 $volume 卷');
    count++;
    units += size;
  }
  return result;
}

/// A render closure contains only the publication inputs. Never capture a
/// source, progress listener, widget or database in an isolate request.
typedef ReviewPhotos = Map<Review,List<EpubIllustration>>;

class EpubRender {
  const EpubRender(this.images, this._build, {this.chapterCount});
  final int? chapterCount;
  final ReviewPhotos images;
  final DownloadEpubResult Function(EpubWriter,ReviewPhotos) _build;
  DownloadEpubResult call(EpubWriter writer) => _build(writer,images);
  EpubRender withImages(ReviewPhotos photos) => EpubRender(photos,_build,chapterCount:chapterCount);
}

EpubRender downloadRender(Book book, Map<String, String> chapters, {
  required DownloadEpubOptions options, DownloadReviewData reviews = const DownloadReviewData(),
  List<int>? cover, DateTime? modified,
  Map<String, List<EpubIllustration>> chapterImages = const {},
  List<Review> preservedReviews = const [],
  PreservedEpubMedia preservedMedia = PreservedEpubMedia.empty,
  bool verifyRecovery = false,
}) {
  final rows = reviews.withImages(const {});
  return EpubRender(options.commentImages ? reviews.images : const {}, (writer, images) => buildDownloadEpub(book, chapters,
    options: options, reviews: rows.withImages(images), cover: cover, modified: modified,
    chapterImages: chapterImages, preservedReviews: preservedReviews, preservedMedia: preservedMedia,
    writer: writer, verifyRecovery: verifyRecovery), chapterCount: book.catalog.length);
}

/// Pure bridge from acquired, authorized chapter text to the same EPUB3 engine
/// used for local export. Missing or blank chapters must never count as success.
DownloadEpubResult buildDownloadEpub(Book book, Map<String, String> chapters, {
  required DownloadEpubOptions options, DownloadReviewData reviews = const DownloadReviewData(),
  List<int>? cover, DateTime? modified,
  Map<String, List<EpubIllustration>> chapterImages = const {},
  List<Review> preservedReviews = const [],
  PreservedEpubMedia preservedMedia = PreservedEpubMedia.empty,
  EpubWriter writer = memoryEpub,
  bool verifyRecovery = false,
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
  final selected = <Review>[...preservedReviews];
  final originals = {for (final row in preservedReviews) EpubReviewRecovery.lookupKey(row): row};
  if (originals.length != preservedReviews.length || preservedReviews.any((r) => r.bookId != book.bookId)) {
    throw StateError('原评论重复或与当前书籍不匹配');
  }
  // Both source adapters feed this boundary. Resolve identity in input order,
  // before a popularity sort can promote a conflicting copy and its photos.
  final fresh = <Object, Review>{};
  var invalid = false, conflict = false;
  for (final row in reviews.reviews) {
    if (row.bookId != book.bookId ||
        !(row.type == ReviewType.book && options.bookReviews ||
          row.type == ReviewType.paragraph && options.paragraphReviews)) {
      continue;
    }
    if (!row.hasExportableContent) {
      invalid = true;
      continue;
    }
    final key = EpubReviewRecovery.lookupKey(row);
    final first = originals[key] ?? fresh[key];
    if (first == null) {
      fresh[key] = row;
    } else if (first.body != row.body || first.rating != row.rating) {
      conflict = true;
    }
  }
  if (invalid) warnings.add('存在无效评价，未计入收录额度');
  if (conflict) warnings.add('同一评价的正文或评分冲突，保留原有或首次有效记录及配图');
  if (options.bookReviews) {
    final bookRows = fresh.values.where((r) => r.type == ReviewType.book);
    final remaining = options.bookReviewLimit - preservedReviews.where((r) => r.type == ReviewType.book).length;
    if (remaining > 0) {
      final accepted = ReviewExporter.select(bookRows.take(remaining), sort: options.sort);
      selected.addAll(accepted.where((r) => !r.isRatingOnly));
      selected.addAll(accepted.where((r) => r.isRatingOnly));
    }
  }
  if (options.paragraphReviews) {
    final byChapter = <String, List<(Review, bool)>>{};
    void group(Review row, bool preserved) {
      final id = row.chapterId;
      if (id == null || !ids.contains(id)) {
        warnings.add('有段评缺少有效章节，未收录');
        return;
      }
      (byChapter[id] ??= []).add((row, preserved));
    }
    for (final row in preservedReviews) {
      if (row.type == ReviewType.paragraph) group(row, true);
    }
    for (final row in ReviewExporter.select(fresh.values.where((r) => r.type == ReviewType.paragraph),
        bookId: book.bookId, sort: options.sort)) {
      group(row, false);
    }
    for (final entry in byChapter.entries) {
      final counts = <int, int>{};
      final index = ReviewAnchorIndex(chapters[entry.key]!
          .replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n'));
      for (final (row, preserved) in entry.value) {
        final location = row.anchor?.locate(index).index;
        if (location == null) {
          if (!preserved) {
            if (verifyRecovery || !preservedMedia.isEmpty || preservedReviews.isNotEmpty) {
              warnings.add('新增段评未能定位，保留原书内容');
            } else {
              selected.add(row); // the independent appendix reports unlocated notes
            }
          }
          continue;
        }
        final count = counts[location] ?? 0;
        if (preserved || count < options.paragraphReviewLimit) {
          if (!preserved) selected.add(row);
          counts[location] = count + 1;
        }
      }
    }
  }
  if (warnings.isNotEmpty && !options.allowWithoutReviews) {
    throw StateError(warnings.join('；'));
  }
  if (preservedReviews.isNotEmpty && selected.length > EpubReviewRecovery.maxRows) {
    throw StateError('合并评论超过普通 EPUB 容量，请保留原文件并缩小范围');
  }
  final config = options.typography;
  final images = <Review, List<EpubIllustration>>{
    ...preservedMedia.bind(preservedReviews, ids),
  };
  if (options.commentImages) {
    var photoConflict = false;
    final included = selected.toSet();
    // Source map iteration order does not select the winning owner. Match
    // accepted objects first. Preserved media always has priority.
    for (final row in selected) {
      final photos = reviews.images[row];
      if (photos != null && photos.isNotEmpty) images.putIfAbsent(row, () => photos);
    }
    for (final entry in reviews.images.entries) {
      final key = EpubReviewRecovery.lookupKey(entry.key);
      final owner = originals[key] ?? fresh[key];
      if (owner == null || !included.contains(owner) || owner.body != entry.key.body ||
          owner.rating != entry.key.rating || entry.value.isEmpty) {
        continue;
      }
      final first = images.putIfAbsent(owner, () => entry.value);
      if (identical(first, entry.value)) continue;
      if (first.length != entry.value.length) {
        photoConflict = true;
        continue;
      }
      for (var i = 0; i < first.length; i++) {
        final a = first[i], b = entry.value[i];
        // Stored slices are revalidated by the writer before publication.
        String digest(EpubIllustration image) =>
            image.storage?.digest ?? sha256.convert(image.bytes).toString();
        if (a.byteLength != b.byteLength || !identical(a, b) && digest(a) != digest(b)) {
          photoConflict = true;
          break;
        }
      }
    }
    if (photoConflict) warnings.add('同一评价配图冲突，保留原有图片和顺序');
  }
  if (preservedMedia.chapters.isNotEmpty && !config.showIllustrations) {
    throw StateError('排版已关闭正文插图，不能无损补评');
  }
  if (preservedMedia.cover != null && !options.needsCover) {
    throw StateError('排版已关闭封面，不能无损补评');
  }
  final titleMetadata = downloadTitleMetadata(book, options.titlePage);
  final volumeLabels = downloadVolumeLabels(book, chapters, options);
  final epub = EpubBook(identifier: book.bookId, title: book.title, author: book.author,
    description: book.intro, coverBytes: options.needsCover ? preservedMedia.cover?.bytes ?? cover : null,
    includeCoverPage: options.cover, titlePage: options.titlePage, groupVolumes: options.preserveVolumes,
    titlePageMetadata: titleMetadata,
    infoFields: {'书名': book.title, '作者': book.author, '书籍 ID': book.bookId,
      '章节数': '${book.catalog.length}', if (book.wordsNum > 0) '字数': '${book.wordsNum}',
      if (book.category?.trim().isNotEmpty == true) '类型': book.category!,
      '上架日期': book.publishedDate?.trim().isNotEmpty == true ? book.publishedDate! : '未知',
      '连载状态': book.publicationStatus?.trim().isNotEmpty == true ? book.publicationStatus! : '未知',
      if (book.tags.trim().isNotEmpty) '标签': book.tags,
      for (final key in ['评分', '评价人数', '评价评论数', '好评率（来源值）', '中评率（来源值）', '差评率（来源值）'])
        if (reviews.evaluationFields[key] != null)
          (key == '评价评论数' ? '评价记录数（含无文字评分）' : key): reviews.evaluationFields[key]!},
    chapters: List.generate(book.catalog.length, (i) {
      final c = book.catalog[i];
      return EpubChapter(id: c.id, title: c.title, content: chapters[c.id]!,
        volume: volumeLabels[i], illustrations: preservedMedia.chapters[c.id] ??
          (options.illustrations ? chapterImages[c.id] ?? const [] : const []));
    }));
  final css = '''${Epub3Exporter.stylesheet}${config.toCss()}
h1 { font-size: 1.2em; text-align: center; margin: 0 0 1.2em; }
.review p, .review-backlink, .no-indent { text-indent: 0; }
.review-image img { max-width: 100%; height: auto; }
.review + .review { border-top: 1px solid rgba(128,128,128,.35); padding-top: .6em; }
''';
  final result = ReviewEpubExporter().export(epub, writer: writer, reviews: selected,
    mode: selected.isEmpty ? ReviewEpubMode.disabled : ReviewEpubMode.groupedFootnotes,
    configuration: config, css: css, modified: modified,
    downloadMarker: options.marker.name, markerColor: options.markerColor,
    markerScale: options.markerScale, customMarkerBytes: options.customMarkerBytes,
    reviewImages: images,
    paragraphSourceCounts: options.paragraphCountMode == ParagraphCountMode.source ? reviews.paragraphSourceCounts : const {},
    preferSourceCount: options.paragraphCountMode == ParagraphCountMode.source);
  warnings.addAll(result.warnings);
  if (result.warnings.isNotEmpty && !options.allowWithoutReviews) {
    throw StateError(result.warnings.join('；'));
  }
  final ReviewEpubAudit audit;
  if (verifyRecovery || !preservedMedia.isEmpty) {
    final recovered = EpubReviewRecovery.readData(result.data, book, reuse: preservedMedia, expectedRows: selected,
        expectedPhotos: {for (final row in selected)
          if (images.containsKey(row)) PreservedEpubMedia.owner(row): images[row]!});
    // Verify the exact new selection as well as the previous publication.
    // Equal counts alone cannot detect a substituted or reassigned row.
    preservedMedia.verifyIn(recovered.media);
    audit = recovered.audit;
    if (recovered.rows.length != selected.length || recovered.rows.length != audit.bookRows + audit.paragraphRows) {
      throw StateError('最终 EPUB 评论核验不一致');
    }
  } else {
    final plain = selected.isEmpty && book.catalog.length >= 256
        ? ReviewEpubAudit.inspectPlain(result.data, book.catalog.length) : null;
    audit = plain ?? EpubDocuments.inspect(result.data, book.catalog.length,
        (archive, documents) => ReviewEpubAudit.inspectArchive(archive, documents: documents,
          onChapterChecked: result.data.onChapterChecked, releaseContents: true),
        maxExpanded: EpubReviewRecovery.maxExpandedBytes, maxDocument: EpubReviewRecovery.maxMetadataBytes);
  }
  warnings.addAll(audit.warnings);
  final expectedBookRows = selected.where((r) => r.type == ReviewType.book);
  final expectedBook = expectedBookRows.length;
  final expectedText = expectedBookRows.where((r) => r.body?.trim().isNotEmpty == true).length;
  final expectedRatings = expectedBookRows.where((r) => r.isRatingOnly).length;
  final expectedParagraph = selected.where((r) => r.type == ReviewType.paragraph).length;
  if (audit.bookRows != expectedBook || audit.paragraphRows != expectedParagraph) {
    warnings.add('实际写入：书评 ${audit.bookRows}/$expectedBook，已定位段评 ${audit.paragraphRows}/$expectedParagraph');
  }
  if (audit.bookTextRows != expectedText || audit.bookRatingRows != expectedRatings) {
    warnings.add('实际写入分类：文字书评 ${audit.bookTextRows}/$expectedText，纯评分 ${audit.bookRatingRows}/$expectedRatings');
  }
  final expectedImages = expectedBookRows.fold<int>(0, (n, row) => n + (images[row]?.length ?? 0));
  final expectedNoteImages = selected.where((r) => r.type == ReviewType.paragraph)
        .fold<int>(0, (n, row) => n + (images[row]?.length ?? 0));
  if (audit.paragraphImageRows != expectedNoteImages) {
    warnings.add('实际写入段评图片 ${audit.paragraphImageRows}/$expectedNoteImages 张');
  }
  if (audit.bookImageRows != expectedImages) {
    warnings.add('实际写入书评图片 ${audit.bookImageRows}/$expectedImages 张');
  }
  if (!options.allowWithoutReviews && warnings.isNotEmpty) throw StateError(warnings.join('；'));
  return DownloadEpubResult.output(result.data, List.unmodifiable(warnings), audit.bookRows, audit.paragraphRows,
    paragraphChapterCount: audit.paragraphChapterCount, bookTextCount: audit.bookTextRows,
    bookRatingOnlyCount: audit.bookRatingRows, bookImageCount: audit.bookImageRows,
    paragraphImageCount: audit.paragraphImageRows);
}

/// Shared metadata for the EPUB and the visual preview.
Map<String, String> downloadTitleMetadata(Book book, EpubTitlePageOptions options) {
  final custom = options.tagBookId == book.bookId;
  final tags = options.tagsFor(book.bookId, book.tags);
  final category = !custom && book.category?.trim().isNotEmpty == true;
  return {
    category ? '类型' : '标签': category ? book.category! : tags.isEmpty ? '未知' : tags.join('、'),
    '上架': book.publishedDate?.trim().isNotEmpty == true ? book.publishedDate! : '未知',
    '${book.wordsNum >= 10000 ? '万字' : '字数'} / ${book.publicationStatus?.trim().isNotEmpty == true ? book.publicationStatus! : '未知'}':
      book.wordsNum <= 0 ? '未知' : book.wordsNum >= 10000 ? (book.wordsNum / 10000).toStringAsFixed(1) : '${book.wordsNum}',
  };
}

/// The normal download and offline integration test share this exact source-to-export path.
Future<DownloadEpubResult> prepareDownloadEpub(Book book, Map<String, String> chapters, {
  required DownloadEpubOptions options, DownloadReviewSource? source,
  List<int>? cover, void Function(String)? onStatus,
  Map<String, String> evaluationFields = const {},
  DownloadContextReviewSource? contextSource,
  List<Review> preservedReviews = const [],
  PreservedEpubMedia preservedMedia = PreservedEpubMedia.empty,
  EpubWriter writer = memoryEpub,
  bool verifyRecovery = false,
  Future<DownloadEpubResult> Function(EpubRender)? background,
  (int, int)? collectionRange,
}) async {
  options.validate();
  if (book.catalog.isEmpty || book.catalog.any((c) => chapters[c.id]?.trim().isNotEmpty != true)) {
    throw StateError('正文不完整，无法生成完整 EPUB');
  }
  var collectionBook = book;
  var collectionChapters = chapters;
  if (collectionRange != null) {
    final (first, last) = collectionRange;
    if (first < 1 || last < first || last > book.catalog.length || last - first + 1 > 100) {
      throw ArgumentError('Invalid collection range');
    }
    final catalog = book.catalog.sublist(first - 1, last);
    collectionBook = book.copyWith(catalog: catalog);
    collectionChapters = {for (final c in catalog) c.id: chapters[c.id]!};
  }
  var data = DownloadReviewData(evaluationFields: evaluationFields);
  if ((options.wantsReviews || options.authorizedOnlineReviews) && (source != null || contextSource != null)) {
    onStatus?.call('正在收录书评和段评...');
    try {
      data = contextSource != null
        ? await contextSource(collectionBook, collectionChapters, options, onStatus)
        : await source!(collectionBook, options);
    } catch (_) {
      if (options.wantsReviews && !options.allowWithoutReviews) {
        throw StateError('评论来源获取失败，未生成完整评论版');
      }
    }
  }
  if (collectionRange != null) {
    final ids = collectionBook.catalog.map((c) => c.id).toSet();
    data = DownloadReviewData(
      reviews: data.reviews.where((r) => r.bookId == book.bookId &&
        (r.type == ReviewType.book || (r.type == ReviewType.paragraph && ids.contains(r.chapterId)))).toList(),
      images: data.images, bookComplete: data.bookComplete, paragraphComplete: data.paragraphComplete,
      paragraphSourceCounts: Map.fromEntries(data.paragraphSourceCounts.entries.where((e) => ids.contains(e.key.$1))),
      evaluationFields: data.evaluationFields, sourceWarnings: data.sourceWarnings);
  }
  if (evaluationFields.isNotEmpty) {
    data = DownloadReviewData(reviews: data.reviews, images: data.images, bookComplete: data.bookComplete,
      paragraphComplete: data.paragraphComplete, paragraphSourceCounts: data.paragraphSourceCounts,
      evaluationFields: {...evaluationFields, ...data.evaluationFields}, sourceWarnings: data.sourceWarnings);
  }
  if (!options.allowWithoutReviews && ((options.bookReviews && !data.bookComplete) ||
      (options.paragraphReviews && !data.paragraphComplete)) && data.sourceWarnings.isNotEmpty) {
    throw StateError(data.sourceWarnings.join('；'));
  }
  onStatus?.call('正在生成 EPUB3...');
  final render = downloadRender(book, chapters, options: options, reviews: data, cover: cover,
    preservedReviews: preservedReviews, preservedMedia: preservedMedia, verifyRecovery: verifyRecovery);
  final result = background == null ? render(writer) : await background(render);
  ReviewDiagnostics.record('epub.result', {'bookRows': result.bookReviewCount, 'paragraphRows': result.paragraphReviewCount, 'bytes': result.length, 'warningCount': result.warnings.length});
  return result.withWarnings({...result.warnings, ...data.sourceWarnings});
}
