import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

class ReviewEpubAudit {
  const ReviewEpubAudit(this.bookRows, this.paragraphRows, this.warnings, {this.paragraphChapterCount = 0});
  final int bookRows, paragraphRows, paragraphChapterCount;
  final List<String> warnings;
  static ReviewEpubAudit inspect(List<int> bytes) =>
    inspectArchive(ZipDecoder().decodeBytes(bytes, verify: true));

  /// Reuse an already verified archive rather than decoding a second copy.
  static ReviewEpubAudit inspectArchive(Archive archive) {
    final warnings = <String>[];
    var books = 0, paragraphs = 0, paragraphChapters = 0;
    bool css(XmlElement e, String name) => (e.getAttribute('class') ?? '').split(' ').contains(name);
    bool review(XmlElement e) => e.name.local == 'article' && css(e, 'review');
    for (final file in archive.files) {
      if (file.name != 'EPUB/reviews.xhtml' && !RegExp(r'^EPUB/text/chapter-\d+\.xhtml$').hasMatch(file.name)) continue;
      final doc = XmlDocument.parse(utf8.decode(file.content));
      final elements = doc.descendants.whereType<XmlElement>().toList();
      if (file.name == 'EPUB/reviews.xhtml') {
        books += elements.where((e) => review(e) && !e.descendants.whereType<XmlElement>().any((v) => css(v, 'unlocated'))).length;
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
      paragraphChapterCount: paragraphChapters);
  }
}
