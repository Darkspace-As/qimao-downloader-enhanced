import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'photo_digest_web.dart' if (dart.library.io) 'publication_digest.dart' show photoDigest;
import 'package:xml/xml.dart';
import 'package:xml/xml_events.dart';
import '../epub_zip.dart';
import 'epub_package_index.dart';
import 'epub_documents.dart';
import '../reviews/review.dart';
import 'book_review_images.dart';
import 'review_marker_audit.dart';
import 'review_photo_binding.dart';

/// This cache lives for one document only. Nothing is reused across files
/// or rounds. Both consumers check the same decoded record and actual bytes.
class ReviewDocumentChecks {
  ReviewDocumentChecks({bool releaseContents=false}):_release=releaseContents;
  final bool _release;
  final _rows = Map<XmlElement, Review?>.identity();
  final _released = Map<ArchiveFile, bool>.identity();

  // Called after the media reader has verified the type, computed the digest
  // and retained a safe reference. Keep proof, never a second decoded copy.
  void releaseVerified(ArchiveFile file, {required bool png}) {
    if(!_release || !_digests.containsKey(file))return;
    _released[file]=png;
    file.clear();
  }
  final _digests = Map<ArchiveFile, String>.identity();

  Review? record(XmlElement article) =>
      _rows.putIfAbsent(article, () => ReviewEpubAudit._record(article));

  String digest(ArchiveFile file, [Uint8List? verified]) =>
      _digests.putIfAbsent(file, () => photoDigest(verified ?? file.content));
}

// Bounded managed inflation avoids one native decompressor per short chapter.
// Check every output path before a write, then both ZIP CRCs before parsing.
class _ChapterBuffer extends OutputMemoryStream {
  _ChapterBuffer() : super(size: 8192);
  int limit = 0;
  void _accept(int n) {
    if (n < 0 || length + n > limit) throw StateError('章节解压长度超限');
  }
  @override
  void writeByte(int value) {
    _accept(1);
    super.writeByte(value);
  }
  @override
  void writeBytes(List<int> bytes, {int? length}) {
    _accept(length ?? bytes.length);
    super.writeBytes(bytes, length: length);
  }
  @override
  void writeStream(InputStream stream) {
    _accept(stream.length);
    super.writeStream(stream);
  }
  @override
  void writeBackReference(int distance, int count) {
    _accept(count);
    super.writeBackReference(distance, count);
  }
  String decode(ArchiveFile file) {
    final raw = file.rawContent;
    if (file.size > 65536 || raw is! ZipFile || raw.compressionMethod != CompressionType.deflate ||
        raw.flags & 1 != 0 || raw.compressedSize > 65536 || raw.header == null) {
      return utf8.decode(file.content);
    }
    clear();
    limit = file.size;
    final src = raw.getStream(decompress: false).toUint8List();
    if (src.length != raw.compressedSize) throw StateError('章节压缩数据不完整');
    final bytes = Inflate(src, output: this, throwOnError: true).getBytes();
    final crc = getCrc32(bytes);
    if (length != limit || crc != raw.crc32 || crc != raw.header!.crc32) {
      throw StateError('章节解压校验失败');
    }
    return utf8.decode(bytes);
  }
}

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
  /// Ordinary, comment-free exports don't require a random-access Archive
  /// of thousands of live ZIP readers. Read the package first so progress
  /// uses the actual spine. Any annotation returns to the full link audit.
  static ReviewEpubAudit? inspectPlain(EpubData data, int expected) {
    final input = data.open();
    try {
      final directory = ZipDirectory();
      ArchiveFile? opf, nav;
      final names = EpubZipNames();
      final pattern = RegExp(r'^EPUB/text/chapter-\d+\.xhtml$');
      var chapters = 0;
      for (final header in directory.headers(input, verify: true)) {
        final name = header.filename;
        if (!names.add(name)) throw StateError('原 EPUB 资源重名');
        if (name == 'EPUB/package.opf') opf = EpubDocuments.entry(header);
        if (name == 'EPUB/nav.xhtml') nav = EpubDocuments.entry(header);
        if (name == 'EPUB/reviews.xhtml') return null;
        if (pattern.hasMatch(name)) chapters++;
      }
      if (names.length != directory.totalCentralDirectoryEntries ||
          chapters != expected || opf == null || opf.size > 4 * 1024 * 1024 ||
          nav == null || nav.size > 16 * 1024 * 1024) {
        throw StateError('清单、目录或章节不完整');
      }
      final index = EpubPackageIndex.fromBytes(opf.content);
      opf.clear();
      index.verifyContents(expected, false);
      for (final path in index.media.keys) {
        if (!names.contains('EPUB/$path')) throw StateError('清单资源缺失');
      }
      index.verifyNavigationBytes(nav.content);
      nav.clear();
      final buffer = _ChapterBuffer();
      var checked = 0;
      for (final header in directory.headers(input, verify: true)) {
        if (!names.remove(header.filename)) throw StateError('核验期间目录改变');
        if (!pattern.hasMatch(header.filename)) continue;
        final file = EpubDocuments.entry(header);
        if (!_plainChapter(buffer.decode(file))) return null;
        file.clear();
        checked++;
        data.onChapterChecked?.call(checked, index.chapterCount);
      }
      if (names.isNotEmpty || checked != expected) throw StateError('未核验全部章节');
      return const ReviewEpubAudit(0, 0, []);
    } finally {
      input.closeSync();
    }
  }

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
    EpubDocuments? documents,
    void Function(ArchiveFile, XmlDocument, Map<String,String>)? onDocument,
    void Function(XmlDocument)? onPackage,
    void Function(int, int)? onChapterChecked,
    void Function(EpubPackageIndex)? onIndex,
    void Function(ArchiveFile, XmlDocument, Map<String,String>, ReviewDocumentChecks)? onRecovery,
    bool releaseContents = false,
  }) {
    final warnings = <String>{};
    var books = 0, paragraphs = 0, paragraphChapters = 0;
    var bookTexts = 0, bookRatings = 0, bookImages = 0, noteImages = 0;
    EpubPackageIndex? package;
    // Ordinary and incremental exports share the same local manifest rules.
    // Incremental image names also encode their content digest.
    var manifest = <String, String>{};
    final opf = archive.findFile('EPUB/package.opf');
    final chapterPath = RegExp(r'^EPUB/text/chapter-\d+\.xhtml$');
    if (opf != null) {
      if (opf.size > 4 * 1024 * 1024) throw StateError('清单超出核验容量');
      final EpubPackageIndex index;
      if (documents != null && onPackage == null) {
        index = EpubPackageIndex.fromBytes(opf.content);
      } else {
        final xml = utf8.decode(opf.content);
        onPackage?.call(XmlDocument.parse(xml));
        index = EpubPackageIndex.parse(xml);
      }
      if (releaseContents) opf.clear();
      index.verifyContents(documents?.chapters ?? archive.where((f) => chapterPath.hasMatch(f.name)).length,
          archive.findFile('EPUB/reviews.xhtml') != null);
      package = index;
      for (var i = 1; i <= index.chapterCount; i++) {
        final path = 'EPUB/text/chapter-$i.xhtml';
        if (!(documents?.contains(path) ?? (archive.findFile(path) != null))) {
          throw StateError('清单所列章节缺失');
        }
      }
      manifest = index.media;
      onIndex?.call(index);
    }
    final markers = ReviewMarkerAudit();
    ReviewDocumentChecks? checks;
    final photos = PhotoBuffer();
    final checkedImages = <String, String>{};
    bool validImage(String src, String? expected) {
      final actual = checkedImages.putIfAbsent(src, () {
        final normal = RegExp(r'^images/review-\d+-\d+\.(png|jpg)$').firstMatch(src);
        final incremental = RegExp(r'^images/rc18-([a-f0-9]{64})\.(png|jpg)$').firstMatch(src);
        if (normal == null && incremental == null) return '';
        final ext = normal?.group(1) ?? incremental!.group(2);
        final mime = ext == 'png' ? 'image/png' : 'image/jpeg';
        final asset = archive.findFile('EPUB/$src');
        if (asset == null || asset.size > BookReviewImages.maxImageBytes || manifest[src] != mime) {
          return '';
        }
        final current=checks;
        if (current!=null && current._released.containsKey(asset)) {
          if (current._released[asset] != (ext=='png')) return '';
          final digest=current._digests[asset]!;
          return incremental == null || digest == incremental.group(1) ? digest : '';
        }
        final bytes = photos.verifiedImage(asset);
        try {
          if (!BookReviewImages.supportedBytes(bytes)) return '';
          if ((ext == 'png') != (bytes.first == 137)) return '';
          final digest = checks?.digest(asset, bytes) ?? photoDigest(bytes);
          return incremental == null || digest == incremental.group(1) ? digest : '';
        } finally {
          if (releaseContents) asset.clear();
        }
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

    var checked = 0;
    void chapterChecked() {
      if (package != null) onChapterChecked?.call(++checked, package.chapterCount);
    }
    final buffer = _ChapterBuffer();
    for (final file in documents?.consume() ?? archive.files) {
      if (file.name != 'EPUB/reviews.xhtml' && !chapterPath.hasMatch(file.name)) continue;
      final xml = buffer.decode(file);
      if (onDocument == null && onRecovery == null && file.name != 'EPUB/reviews.xhtml' &&
          _plainChapter(xml)) {
        if (releaseContents) file.clear();
        chapterChecked();
        continue;
      }
      final doc = XmlDocument.parse(xml);
      onDocument?.call(file, doc, manifest);
      if (onRecovery != null) {
        checks = ReviewDocumentChecks(releaseContents:releaseContents);
        onRecovery(file, doc, manifest, checks);
      }
      if (releaseContents) file.clear();
      final elements = doc.descendants.whereType<XmlElement>().toList();
      if (file.name == 'EPUB/reviews.xhtml') {
        for (final article in elements.where((e) => review(e) &&
            !e.descendants.whereType<XmlElement>().any((v) => css(v, 'unlocated')))) {
          books++;
          bookImages += images(article, note: false);
          if (article.getAttribute('data-maofan-review') == null) continue;
          final row = checks == null ? _record(article) : checks.record(article);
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
            final row = checks == null ? _record(article) : checks.record(article);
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
      chapterChecked();
    }
    // Once chapter payloads are released the navigation document no longer
    // competes with their raw ZIP state. It is still checked before success.
    if (package != null) {
      final nav = archive.findFile('EPUB/nav.xhtml');
      if (nav == null || nav.size > 16 * 1024 * 1024) throw StateError('目录缺失或超限');
      if (documents != null) {
        package.verifyNavigationBytes(nav.content);
      } else {
        package.verifyNavigation(utf8.decode(nav.content));
      }
      if (releaseContents) nav.clear();
    }
    for (final href in markers.missing.toList()) {
      final asset = archive.findFile('EPUB/$href');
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

  // Parse the complete document with the same XML validation as XmlDocument.
  // Switch to the full link and anchor checks for any ID or review markup.
  static bool _plainChapter(String xml) {
    for (final event in parseEvents(xml, validateNesting: true, validateDocument: true)) {
      if (event is! XmlStartElementEvent) continue;
      if (event.localName == 'article' || event.localName == 'aside') return false;
      for (final attr in event.attributes) {
        if (attr.name == 'id' || attr.name == 'data-maofan-review' ||
            attr.name == 'class' && attr.value.contains('review')) {
          return false;
        }
      }
    }
    return true;
  }
}
