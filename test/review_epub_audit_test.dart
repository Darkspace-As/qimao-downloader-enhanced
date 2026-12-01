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
  test('broken links do not count as linked paragraphs', () {
    final result = ReviewEpubAudit.inspect(sample('<html><body><p><a id="r" class="review-reference" href="#missing"/></p>'
      '<aside id="n" class="review-footnote"><a class="review-backlink" href="#r"/><article class="review">原创</article></aside></body></html>'));
    expect(result.bookRows, 1);
    expect(result.paragraphRows, 0);
    expect(result.warnings, isNotEmpty);
  });
}
