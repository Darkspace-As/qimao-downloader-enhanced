import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/enhanced/download/fanqie_novel_bundle.dart';
import 'package:swiftcat_downloader/enhanced/download/download_epub.dart';
import 'package:swiftcat_downloader/enhanced/reviews/review_anchor.dart';

void main() {
  final data = <String, dynamic>{'version': 1, 'source': 'fanqie', 'bookId': '123', 'title': '原创小说', 'author': '原创作者',
    'chapters': [{'id': '1', 'title': '第一章', 'content': '原创第一段'}, {'id': '2', 'title': '第二章', 'content': '原创第二段'}],
    'reviews': [{'type': 'book', 'source': 'fanqie', 'bookId': '123', 'id': 'r1', 'body': '原创书评'}]};
  test('authorized offline novel uses independent identity and shared EPUB engine', () {
    final bundle = FanqieNovelBundle.parse(jsonEncode(data));
    expect(bundle.book.bookId, 'fanqie:123');
    expect(bundle.reviews.single.bookId, bundle.book.bookId);
    expect(bundle.selectBook(2, 2).catalog.single.id, '2');
    final result = bundle.exportEpub(const DownloadEpubOptions(bookReviews: true, paragraphReviews: true), 1, 2);
    expect(result.bookReviewCount, 1);
    expect(result.paragraphReviewCount, 0);
    expect(result.bytes, isNotEmpty);
    expect(result.warnings, isNotEmpty);
  });
  test('TXT handoff preserves preface and supports same-book reviews', () {
    final bundle = FanqieNovelBundle.fromTxt('前言\n第一章 原创\n正文一\n第二章 原创\n正文二',
      id: '123', title: '原创小说', author: '作者');
    expect(bundle.book.catalog.length, 3);
    expect(bundle.chapters.values.join('\n'), contains('前言'));
    expect(bundle.chapters.values.join('\n'), contains('正文二'));
    final merged = bundle.withReviewFile(jsonEncode({'version': 1, 'reviews': [
      {'type':'book','source':'fanqie','bookId':'123','id':'r1','body':'原创评价'},
    ]}));
    expect(merged.reviews.single.bookId, 'fanqie:123');
    final result = merged.exportEpub(const DownloadEpubOptions(bookReviews:true), 1, 3);
    expect(result.bookReviewCount, 1);
    expect(() => bundle.withReviewFile(jsonEncode({'version':1,'reviews':[
      {'type':'book','source':'fanqie','bookId':'other','id':'r1','body':'原创评价'},
    ]})), throwsFormatException);
  });
  test('authorized paragraph records export actual anchored comments without claiming completeness', () {
    final bundle = FanqieNovelBundle.parse(jsonEncode(data));
    final row = {'type': 'paragraph', 'source': 'fanqie', 'bookId': '123', 'id': 'p1',
      'chapterId': '1', 'body': '原创段评', 'anchor': ReviewAnchor(index: 0, text: '原创第一段').toJson()};
    final merged = bundle.withReviewFile(jsonEncode({'version': 1, 'reviews': [row]}));
    expect(merged.reviews.length, 2);
    final first = merged.exportEpub(const DownloadEpubOptions(), 1, 1);
    expect(first.bookReviewCount, 1);
    expect(first.paragraphReviewCount, 1);
    expect(first.paragraphChapterCount, 1);
    expect(first.warnings, isNotEmpty);
    final second = merged.exportEpub(const DownloadEpubOptions(), 2, 2);
    expect(second.paragraphReviewCount, 0);
    expect(() => bundle.withReviewFile(jsonEncode({'version': 1, 'reviews': [
      {...row, 'anchor': ReviewAnchor(index: 0, text: '原创第一').toJson()},
    ]})), throwsFormatException);
    expect(() => bundle.withReviewFile(jsonEncode({'version': 1, 'reviews': [
      {...row, 'source': 'moyue'},
    ]})), throwsFormatException);
    final ambiguous = FanqieNovelBundle.parse(jsonEncode({...data,
      'chapters': [{'id': '1', 'title': '第一章', 'content': '原创第一段\n原创第一段'}]}));
    expect(() => ambiguous.withReviewFile(jsonEncode({'version': 1, 'reviews': [row]})),
      throwsFormatException);
  });

  test('local review pictures survive shared EPUB and respect the image switch', () {
    const png = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+a5XkAAAAASUVORK5CYII=';
    final bundle = FanqieNovelBundle.parse(jsonEncode({...data, 'reviewImages': [
      {'reviewId': 'r1', 'images': [png]},
    ]}));
    expect(bundle.reviewImages.length, 1);
    final row = {'type': 'paragraph', 'source': 'fanqie', 'bookId': '123', 'id': 'r1',
      'chapterId': '2', 'body': '原创段评', 'anchor': ReviewAnchor(index: 0, text: '原创第二段').toJson()};
    String attachment(String chapter) => jsonEncode({'version': 1, 'reviews': [row], 'reviewImages': [
      {'chapterId': chapter, 'reviewId': 'r1', 'images': [png]},
    ]});
    expect(() => bundle.withReviewFile(attachment('1')), throwsFormatException);
    final added = bundle.withReviewFile(attachment('2'));
    final all = added.exportEpub(const DownloadEpubOptions(), 1, 2);
    expect(all.bookImageCount, 1);
    expect(all.paragraphImageCount, 1);
    expect(added.exportEpub(const DownloadEpubOptions(), 1, 1).paragraphImageCount, 0);
    expect(added.exportEpub(const DownloadEpubOptions(commentImages: false), 1, 2).paragraphImageCount, 0);
    expect(bundle.exportEpub(const DownloadEpubOptions(paragraphReviews: false), 1, 2).bookImageCount, 1);
    expect(bundle.exportEpub(const DownloadEpubOptions(commentImages: false), 1, 2).bookImageCount, 0);
    expect(() => FanqieNovelBundle.parse(jsonEncode({...data, 'reviewImages': [
      {'reviewId': 'other', 'images': [png]},
    ]})), throwsFormatException);
    expect(() => FanqieNovelBundle.parse(jsonEncode({...data, 'reviewImages': [
      {'reviewId': 'r1', 'images': ['https://example.org/picture.png']},
    ]})), throwsFormatException);
  });

  test('reject wrong source, mixed book and invalid chapter range', () {
    expect(() => FanqieNovelBundle.parse(jsonEncode({...data, 'source': 'qimao'})), throwsFormatException);
    expect(() => FanqieNovelBundle.parse(jsonEncode({...data, 'reviews': [
      {'type': 'book', 'source': 'fanqie', 'bookId': 'other', 'id': 'r', 'body': '原创'},
    ]})), throwsFormatException);
    final bundle = FanqieNovelBundle.parse(jsonEncode(data));
    expect(() => bundle.selectBook(1, 3), throwsRangeError);
  });
}
