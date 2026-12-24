import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/enhanced/download/review_epub_audit.dart';

List<int> sample(String chapter) {
  final a = Archive();
  a.addFile(ArchiveFile.string('EPUB/reviews.xhtml', '<html><body><article class="review">原创书评</article></body></html>'));
  a.addFile(ArchiveFile.string('EPUB/text/chapter-1.xhtml', chapter));
  return ZipEncoder().encode(a);
}
void main() {
  test('counts only physically written comments with reciprocal paragraph anchors', () {
    final result = ReviewEpubAudit.inspect(sample('<html><body><p>原创正文<a id="r" class="review-reference" href="#n"/></p>'
      '<aside id="n" class="review-footnote"><a class="review-backlink" href="#r"/>'
      '<article class="review">原创段评</article></aside></body></html>'));
    expect(result.bookRows, 1);
    expect(result.paragraphRows, 1);
    expect(result.warnings, isEmpty);
  });
  test('duplicate anchor IDs and non-link returns are never counted as verified notes', () {
    for (final invalid in ['<p id="n"/>', '<p id="r"/>', '<span class="review-backlink" href="#r"/>']) {
      final badLink = invalid.startsWith('<span');
      final result = ReviewEpubAudit.inspect(sample('<html><body><p><a id="r" class="review-reference" href="#n"/></p>'
        '${badLink ? "" : invalid}<aside id="n" class="review-footnote">'
        '${badLink ? invalid : '<a class="review-backlink" href="#r"/>'}'
        '<article class="review">段评</article></aside></body></html>'));
      expect(result.paragraphRows, 0);
      expect(result.warnings, isNotEmpty);
    }
  });
  test('a bubble pointing at unrelated text is not a valid footnote', () {
    final result = ReviewEpubAudit.inspect(sample('<html><body><p><a id="r" class="review-reference" href="#n"/></p>'
      '<p id="n">正文</p></body></html>'));
    expect(result.warnings, isNotEmpty);
  });
  test('broken links do not count as linked paragraphs', () {
    final result = ReviewEpubAudit.inspect(sample('<html><body><p><a id="r" class="review-reference" href="#missing"/></p>'
      '<aside id="n" class="review-footnote"><a class="review-backlink" href="#r"/><article class="review">原创</article></aside></body></html>'));
    expect(result.bookRows, 1);
    expect(result.paragraphRows, 0);
    expect(result.warnings, isNotEmpty);
  });
}
