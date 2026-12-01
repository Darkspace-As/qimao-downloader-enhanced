import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/models/book.dart';
import 'package:swiftcat_downloader/enhanced/download/download_epub.dart';
import 'package:swiftcat_downloader/enhanced/reviews/review.dart';
import 'package:xml/xml.dart';

Book sample() => Book(bookId: 'sample', title: '原创测试书', author: '测试作者',
  intro: '原创简介', wordsNum: 12, tags: '测试', imgUrl: '',
  catalog: [BookChapter(id: 'one', title: '第一章', sort: 1)]);
const chapters = {'one': '原创段落一\n原创段落二'};
final data = DownloadReviewData(bookComplete: true, paragraphComplete: true, reviews: [
  Review(type: ReviewType.book, bookId: 'sample', body: '原创测试书评'),
  Review(type: ReviewType.paragraph, bookId: 'sample', chapterId: 'one',
    body: '原创测试段评', anchor: ReviewAnchor.capture(['原创段落一', '原创段落二'], 0)),
  Review(type: ReviewType.book, bookId: 'other', body: 'foreign'),
]);
String read(Archive archive, String path) => utf8.decode(archive.findFile(path)!.content);

void main() {
  test('ordinary download bridge makes EPUB3 with front information', () {
    final result = buildDownloadEpub(sample(), chapters,
      options: const DownloadEpubOptions(bookReviews: false, paragraphReviews: false));
    final zip = ZipDecoder().decodeBytes(result.bytes, verify: true);
    expect(read(zip, 'EPUB/info.xhtml'), contains('原创测试书'));
    expect(read(zip, 'EPUB/nav.xhtml'), contains('info.xhtml'));
    expect(read(zip, 'EPUB/styles/book.css'), contains('0.6em'));
    expect(zip.findFile('EPUB/reviews.xhtml'), isNull);
    expect(result.warnings, isEmpty);
  });

  test('book and paragraph reviews appear in ordinary download output', () {
    final result = buildDownloadEpub(sample(), chapters,
      options: const DownloadEpubOptions(), reviews: data);
    final zip = ZipDecoder().decodeBytes(result.bytes, verify: true);
    expect(result.bookReviewCount, 1);
    expect(result.paragraphReviewCount, 1);
    expect(read(zip, 'EPUB/reviews.xhtml'), contains('原创测试书评'));
    expect(read(zip, 'EPUB/reviews.xhtml'), isNot(contains('foreign')));
    expect(read(zip, 'EPUB/info.xhtml'), contains('reviews.xhtml'));
    final chapter = read(zip, 'EPUB/text/chapter-1.xhtml');
    expect(chapter, contains('原创测试段评'));
    expect(chapter, contains('download-review-bubble'));
    final opf = XmlDocument.parse(read(zip, 'EPUB/package.opf'));
    final refs = opf.descendants.whereType<XmlElement>()
      .where((e) => e.name.local == 'itemref').map((e) => e.getAttribute('idref')).toList();
    expect(refs.indexOf('book-info'), lessThan(refs.indexOf('review-appendix')));
    expect(refs.indexOf('review-appendix'), lessThan(refs.indexOf('chapter-1')));
  });

  test('review switches and numeric marker actually change output', () {
    final result = buildDownloadEpub(sample(), chapters, reviews: data,
      options: const DownloadEpubOptions(bookReviews: false,
        marker: DownloadReviewMarker.number, layout: DownloadEpubLayout.compact));
    final zip = ZipDecoder().decodeBytes(result.bytes);
    expect(zip.findFile('EPUB/reviews.xhtml'), isNull);
    final chapter = read(zip, 'EPUB/text/chapter-1.xhtml');
    expect(chapter, contains(' [1]'));
    expect(chapter, isNot(contains('class="download-review-bubble"')));
    expect(read(zip, 'EPUB/styles/book.css'), contains('0.25em'));
  });

  test('missing chapters fail and unavailable reviews never silently succeed', () {
    expect(() => buildDownloadEpub(sample(), {}, options: const DownloadEpubOptions()), throwsStateError);
    expect(() => buildDownloadEpub(sample(), chapters, options: const DownloadEpubOptions()), throwsStateError);
    final result = buildDownloadEpub(sample(), chapters,
      options: const DownloadEpubOptions(allowWithoutReviews: true));
    expect(result.warnings, hasLength(2));
    expect(result.bookReviewCount, 0);
    expect(result.paragraphReviewCount, 0);
  });

  test('empty verified review result is distinct from unavailable', () {
    final result = buildDownloadEpub(sample(), chapters, options: const DownloadEpubOptions(),
      reviews: const DownloadReviewData(bookComplete: true, paragraphComplete: true));
    expect(result.warnings, isEmpty);
    expect(result.bookReviewCount, 0);
  });
}
