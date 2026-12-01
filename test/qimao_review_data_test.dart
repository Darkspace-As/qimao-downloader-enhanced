import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/enhanced/download/download_epub.dart';
import 'package:swiftcat_downloader/enhanced/download/qimao_review_data.dart';
import 'package:swiftcat_downloader/enhanced/reviews/review.dart';
import 'package:swiftcat_downloader/models/book.dart';

final book = Book(bookId: '123', title: '原创测试', author: '测试作者', intro: '',
  wordsNum: 10, tags: '', imgUrl: '', catalog: [
    BookChapter(id: 'c1', title: '第一章', sort: 1),
  ]);
final bookResponse = <String, dynamic>{'data': {
  'evaluates_info': {'score': '9.2', 'eval_people_count': '0', 'eval_comment_count': 2, 'positive_percent': '98%'},
  'list': [
    {'user_info': {'nickname': '测试甲'}, 'content': '原创书评'},
    {'user_info': {'nickname': '测试甲'}, 'content': '原创书评'},
  ],
}};
final paragraphResponse = <String, dynamic>{'data': {
  'hot_zone': {'comment_count': 5, 'comment_list': [
    {'user_info': {'nickname': '测试乙'}, 'content': '原创段评'},
  ]},
  'time_zone': {'comment_count': 5, 'comment_list': [
    {'user_info': {'nickname': '测试乙'}, 'content': '原创段评'},
    {'user_info': {'nickname': '测试丙'}, 'content': '另一条原创段评'},
  ]},
}};

void main() {
  test('reported score, people and comments are independent; zero is retained', () {
    final parsed = QimaoReviewImport.book('123', bookResponse);
    expect(parsed.evaluation.fields, {'评分': '9.2', '评价人数': '0',
      '评价评论数': '2', '好评率（来源值）': '98'});
    expect(parsed.reviews.length, 1);
    expect(parsed.reviews.single.nickname, '测试甲');
    expect(parsed.reviews.single.likes, isNull);
    final missing = BookEvaluation.fromJson({'eval_comment_count': 15, 'score': 'NaN'});
    expect(missing.peopleCount, isNull);
    expect(missing.score, isNull);
    expect(missing.fields, {'评价评论数': '15'});
  });
  test('overlapping paragraph zones deduplicate without adding reported counts', () {
    final anchor = ReviewAnchor(index: 0, text: '原创正文');
    final parsed = QimaoReviewImport.paragraph(book: book, chapterId: 'c1', paragraphId: 'real-id',
      anchor: anchor, root: paragraphResponse);
    expect(parsed.reviews.length, 2);
    expect(parsed.reportedCount, 5);
    expect(parsed.reviews.first.anchor!.locate(['原创正文']).index, 0);
    expect(parsed.reviews.first.anchor!.locate(['不同正文']).index, isNull);
    expect(() => QimaoReviewImport.paragraph(book: book, chapterId: 'wrong', paragraphId: 'real-id',
      anchor: anchor, root: paragraphResponse), throwsFormatException);
  });
  test('bundle is book-scoped and rejects duplicate mapping', () {
    final entry = {'chapterId': 'c1', 'paragraphId': 'real-id', 'index': 0,
      'text': '原创正文', 'response': paragraphResponse};
    final root = {'bookId': '123', 'bookResponse': bookResponse, 'paragraphs': [entry]};
    final session = QimaoReviewImport.bundle(book, root);
    expect(session.toDownload(book).reviews.length, 3);
    expect(session.toDownload(book).bookComplete, isFalse);
    expect(session.toDownload(book).paragraphComplete, isFalse);
    expect(() => QimaoReviewImport.bundle(book, {...root, 'bookId': 'other'}), throwsFormatException);
    expect(() => QimaoReviewImport.bundle(book, {...root, 'paragraphs': [entry, entry]}), throwsFormatException);
  });
  test('first-page response needs partial consent and produces actual EPUB footnotes', () async {
    final parsed = QimaoReviewImport.paragraph(book: book, chapterId: 'c1', paragraphId: 'real-id',
      anchor: ReviewAnchor(index: 0, text: '原创正文'), root: paragraphResponse);
    final session = QimaoReviewSession(bookReviews: QimaoReviewImport.book('123', bookResponse))
      .withParagraph('c1', 'real-id', parsed);
    final data = session.toDownload(book);
    const chapters = {'c1': '原创正文\n另一段'};
    expect(() => buildDownloadEpub(book, chapters, options: const DownloadEpubOptions(), reviews: data),
      throwsStateError);
    final output = await prepareDownloadEpub(book, chapters,
      options: const DownloadEpubOptions(allowWithoutReviews: true),
      source: (_, _) async => data);
    final zip = ZipDecoder().decodeBytes(output.bytes, verify: true);
    String read(String path) => utf8.decode(zip.findFile(path)!.content);
    expect(read('EPUB/info.xhtml'), contains('9.2'));
    expect(read('EPUB/info.xhtml'), contains('评价人数'));
    expect(read('EPUB/reviews.xhtml'), contains('原创书评'));
    expect(read('EPUB/text/chapter-1.xhtml'), contains('原创段评'));
    expect(output.warnings, isNotEmpty);
  });
  test('ratings export even when review switches are disabled; no source call', () async {
    final result = await prepareDownloadEpub(book, {'c1': '原创正文'},
      options: const DownloadEpubOptions(bookReviews: false, paragraphReviews: false),
      evaluationFields: QimaoReviewImport.book('123', bookResponse).evaluation.fields,
      source: (_, _) async => throw StateError('must not call review source'));
    final zip = ZipDecoder().decodeBytes(result.bytes);
    final info = utf8.decode(zip.findFile('EPUB/info.xhtml')!.content);
    expect(info, contains('评分'));
    expect(info, contains('评价人数'));
    expect(zip.findFile('EPUB/reviews.xhtml'), isNull);
    expect(result.warnings, isEmpty);
  });
}
