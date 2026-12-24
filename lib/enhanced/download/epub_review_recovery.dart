import 'dart:convert';
import 'dart:typed_data';
import '../epub_zip.dart';
import '../epub3_exporter.dart' show EpubIllustration;
import 'package:archive/archive.dart';
import 'package:xml/xml.dart';
import '../reviews/review.dart';
import '../../models/book.dart';
import 'review_epub_audit.dart';
import 'preserved_epub_media.dart';

/// Recover only metadata attached to actually rendered comments in a verified
/// app-generated EPUB. Never infer missing legacy IDs or merge by text alone.
class EpubReviewRecovery {
  const EpubReviewRecovery(this.rows, this.legacy, this.hasImages, {required this.audit, this.description = '', this.media = PreservedEpubMedia.empty, this.legacyRows = 0, this.hasBodyIllustrations = false, this.evaluationFields = const {}});
  final List<Review> rows;
  final PreservedEpubMedia media;
  final ReviewEpubAudit audit;
  final String description;
  final Map<String,String> evaluationFields;
  final bool legacy, hasImages;
  final int legacyRows;
  final bool hasBodyIllustrations;
  bool get supportsLosslessMerge => !legacy && (!hasImages || media.reviews.isNotEmpty) &&
      (!hasBodyIllustrations || media.chapters.isNotEmpty);
  static const maxFileBytes = 128 * 1024 * 1024;
  static const maxRows = 10000;
  static const maxMetadataBytes = 16 * 1024 * 1024;
  static const maxExpandedBytes = 256 * 1024 * 1024;

  static String identity(Review r) => jsonEncode([
    r.source, r.bookId, r.type.name, r.chapterId, r.anchor?.hash,
    r.anchor?.index, r.id ?? r.toJson(),
  ]);

  static EpubReviewRecovery read(List<int> bytes, Book book, {
    void Function(String chapterId, String body)? onChapter,
    PreservedEpubMedia reuse = PreservedEpubMedia.empty,
  }) {
    if (bytes.length > maxFileBytes) throw StateError('原 EPUB 超过补评读取上限');
    return readData(MemoryEpub(bytes is Uint8List ? bytes : Uint8List.fromList(bytes)), book,
        onChapter: onChapter, reuse: reuse);
  }

  static EpubReviewRecovery readData(EpubData data, Book book, {
    void Function(String chapterId, String body)? onChapter,
    PreservedEpubMedia reuse = PreservedEpubMedia.empty,
    Map<String, List<EpubIllustration>> expectedPhotos = const {},
  }) {
    if (data.length > maxFileBytes) throw StateError('原 EPUB 超过补评读取上限');
    return data.inspect((archive) => _recover(data, archive, book, onChapter, reuse, expectedPhotos));
  }

  static EpubReviewRecovery _recover(EpubData data, Archive archive, Book book,
      void Function(String, String)? onChapter, PreservedEpubMedia reuse, Map<String,List<EpubIllustration>> expectedPhotos) {
    var expandedBytes = 0;
    final files = <String, ArchiveFile>{};
    for (final file in archive.files) {
      expandedBytes += file.size;
      if (expandedBytes > maxExpandedBytes) {
        throw StateError('原 EPUB 解压容量超限或存在重复资源');
      }
      if (file.name.endsWith('.xhtml') && file.size > maxMetadataBytes) throw StateError('评论章节过大');
      files[file.name] = file;
    }
    final images = EpubMediaReader(files, data: data, reuse: reuse, expectedPhotos: expectedPhotos);
    var manifest = <String,String>{};
    final hasBodyIllustrations = archive.files.any((f) => f.name.startsWith('EPUB/images/illustration-'));
    final rows = <Review>[];
    final seen = <String>{};
    var legacy = false, hasImages = false, units = 0, legacyRows = 0;
    // Inspect and recover each document in one parse. Never hold the DOMs
    // for the entire book in memory.
    var packageVerified = false;
    var description = '';
    final chapters = <int>{};
    final audit = ReviewEpubAudit.inspectArchive(archive, releaseContents: true, onPackage: (package) {
      final identifier = package.descendants.whereType<XmlElement>().where((e) =>
          e.name.local == 'identifier' && e.getAttribute('id') == 'book-id');
      description = package.descendants.whereType<XmlElement>()
          .where((e) => e.name.local == 'description').firstOrNull?.innerText ?? '';
      packageVerified = identifier.length == 1 && identifier.single.innerText == book.bookId &&
          package.rootElement.getAttribute('unique-identifier') == 'book-id';
    }, onDocument: (file, document, resources) {
      manifest = resources;
      final match = RegExp(r'^EPUB/text/chapter-(\d+)\.xhtml$').firstMatch(file.name);
      final index = match == null ? null : int.parse(match[1]!) - 1;
      if (index != null && (index < 0 || index >= book.catalog.length)) {
        throw StateError('原 EPUB 章节身份不一致');
      }
      if (index != null) {
        if (!chapters.add(index)) throw StateError('原书章节编号重复');
        final chapterId = book.catalog[index].id;
        images.chapter(document, index + 1, chapterId, manifest);
        if (onChapter != null) {
          final sections = document.findAllElements('section').where((e) => e.getAttribute('class') == 'chapter');
          if (sections.length != 1) throw StateError('正文结构不支持补评');
          final paragraphs = sections.single.childElements.where((e) =>
              e.name.local == 'p' && e.getAttribute('class') == null);
          final body = paragraphs.map((p) => p.children.map((node) {
            if (node is XmlText) return node.value;
            if (node is XmlElement && node.name.local == 'a' && node.getAttribute('class') == 'review-reference') return '';
            throw StateError('正文包含无法无损还原的排版');
          }).join()).join('\n');
          if (body.trim().isEmpty) throw StateError('原书正文缺失');
          onChapter(chapterId, body);
        }
      }
      for (final article in document.descendants.whereType<XmlElement>().where((e) =>
          e.name.local == 'article' && (e.getAttribute('class') ?? '').split(' ').contains('review'))) {
        if (rows.length + legacyRows >= maxRows) {
          throw StateError('原评论超过补评容量');
        }
        if (article.descendants.whereType<XmlElement>().any((e) => e.name.local == 'img')) hasImages = true;
        final encoded = article.getAttribute('data-maofan-review');
        if (encoded == null) {
          legacy = true;
          legacyRows++;
          continue;
        }
        units += encoded.length;
        if (units > maxMetadataBytes) throw StateError('原评论超过补评容量');
        final row = Review.fromJson(jsonDecode(utf8.decode(base64Decode(encoded))) as Map<String, dynamic>);
        if (row.bookId != book.bookId ||
            (index == null ? row.type != ReviewType.book :
              row.type != ReviewType.paragraph || row.chapterId != book.catalog[index].id || row.anchor == null)) {
          throw StateError('原评论身份或定位信息无效');
        }
        if (!seen.add(identity(row))) throw StateError('原 EPUB 评论身份重复，无法安全合并');
        images.article(article, row, manifest);
        rows.add(row);
      }
    });
    if (!packageVerified || chapters.length != book.catalog.length) {
      throw StateError('书籍身份或章节目录不一致');
    }
    if (!legacy) {
      if (audit.warnings.isNotEmpty || audit.bookRows != rows.where((r) => r.type == ReviewType.book).length ||
          audit.paragraphRows != rows.where((r) => r.type == ReviewType.paragraph).length) {
        throw StateError('评论节点或双向链接不完整，无法安全合并');
      }
    }
    // Retain only the known evaluation fields from the verified app-generated info page.
    final evaluation=<String,String>{};
    final info=archive.findFile('EPUB/info.xhtml');
    if(info!=null&&info.size<=maxMetadataBytes){
      final doc=XmlDocument.parse(utf8.decode(info.content));
      for(final element in doc.descendants.whereType<XmlElement>()){
        if(element.name.local=='h2'){break;}
        if(element.name.local!='p'){continue;}
        final line=element.innerText;
        for(final key in ['评分','评价人数','评价记录数（含无文字评分）','好评率（来源值）','中评率（来源值）','差评率（来源值）']){
          if(line.startsWith('$key：')){
            evaluation[key=='评价记录数（含无文字评分）'?'评价评论数':key]=line.substring(key.length+1);
          }
        }
      }
    }
    return EpubReviewRecovery(List.unmodifiable(rows), legacy, hasImages, legacyRows: legacyRows,
      audit: audit, description: description, media: legacy ? PreservedEpubMedia.empty : images.finish(manifest),
      hasBodyIllustrations: hasBodyIllustrations,evaluationFields:Map.unmodifiable(evaluation));
  }

  static void verifyPreserved(EpubReviewRecovery output, Iterable<Review> expected,
      {PreservedEpubMedia media = PreservedEpubMedia.empty}) {
    if (output.legacy) throw StateError('补评输出恢复信息缺失');
    media.verifyIn(output.media);
    final actual = {for (final r in output.rows) identity(r): jsonEncode(r.toJson())};
    for (final row in expected) {
      if (actual[identity(row)] != jsonEncode(row.toJson())) {
        throw StateError('补评副本未完整保留原评论，原文件不变');
      }
    }
  }
}
