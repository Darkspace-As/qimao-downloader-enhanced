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
  test('authorized imports reject cross-page ID conflicts and impossible totals', () {
    Map<String, dynamic> page(String body, int total) => {'data': {
      'evaluates_info': {'eval_comment_count': total},
      'list': [{'comment_id': 'x', 'content': body}]
    }};
    expect(() => QimaoReviewImport.bookPages('123', [page('甲', 1), page('乙', 1)]), throwsFormatException);
    expect(() => QimaoReviewImport.bookInput('123', page('甲', 0)), throwsFormatException);
    expect(QimaoReviewImport.bookPages('123', [page('甲', 1), page('甲', 1)]).reviews.length, 1);
  });

  test('Qimao chapter-scoped paragraph attachments survive local EPUB export', () {
    const png = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+a5XkAAAAASUVORK5CYII=';
    final result = QimaoReviewImport.bundle(book, {'bookId': '123', 'paragraphs': [
      {'chapterId': 'c1', 'paragraphId': 'p1', 'index': 0, 'text': '正文',
       'response': {'data': {'comment_list': [{'comment_id': 'x', 'content': '段评'}]}}}
    ], 'reviewImages': [{'chapterId': 'c1', 'reviewId': 'x', 'images': [png]}]});
    final out = buildDownloadEpub(book, {'c1': '正文'}, reviews: result.toDownload(book),
      options: const DownloadEpubOptions(allowWithoutReviews: true));
    expect(out.paragraphImageCount, 1);
    expect(out.bookImageCount, 0);
  });

  test('numeric source cursor follows next page and invalid cursor preserves rows', () async {
    final calls = <String?>[];
    final (result, warning) = await QimaoReviewImport.loadBookPreview('123', 2, (cursor) async {
      calls.add(cursor);
      return {'data': {'list': [{'comment_id': '${calls.length}', 'content': '原创书评'}], 'next_id': cursor == null ? 123 : {'bad': true}}};
    }, interval: Duration.zero);
    expect(calls, [null, '123']);
    expect(result.reviews.length, 2);
    // Valid rows are retained, but reaching the target does not validate a malformed cursor.
    expect(warning, contains('游标格式异常'));
    expect(result.cursorInvalid, isTrue);
    final parsed = QimaoReviewImport.book('123', {'data': {'list': [{'content': '原创'}, null], 'next_id': []}});
    expect(parsed.reviews.length, 1);
    expect(parsed.skippedRows, 1);
    expect(parsed.cursorInvalid, isTrue);
  });
  test('malformed optional zone retains independent valid paragraph list', () {
    final parsed = QimaoReviewImport.paragraph(book: book, chapterId: 'c1', paragraphId: 'real-id',
      anchor: ReviewAnchor(index: 0, text: '原创正文'), root: {'data': {
        'hot_zone': {'comment_list': 'bad'}, 'time_zone': {'comment_list': [{'content': '有效段评'}], 'next_id': []},
      }});
    expect(parsed.reviews.single.body, '有效段评');
    expect(parsed.skippedRows, 1);
    expect(parsed.cursorInvalid, isTrue);
  });
  test('optional empty paragraph zones and invalid rows retain valid comments', () {
    for (final zone in [null, {}, [], {'comment_list': null}]) {
      final parsed = QimaoReviewImport.paragraph(book: book, chapterId: 'c1', paragraphId: 'real-id',
        anchor: ReviewAnchor(index: 0, text: '原创正文'), root: {'data': {
          'hot_zone': zone,
          'time_zone': {'comment_count': 3, 'comment_list': [
            {'comment_id': '1', 'content': ''},
            {'comment_id': '2', 'content': '原创有效段评'},
          ]},
        }});
      expect(parsed.reviews.single.body, '原创有效段评');
      expect(parsed.skippedRows, 1);
      expect(parsed.reportedCount, 3);
    }
    expect(() => QimaoReviewImport.paragraph(book: book, chapterId: 'c1', paragraphId: 'real-id',
      anchor: ReviewAnchor(index: 0, text: '原创正文'), root: {'data': {
        'time_zone': {'comment_list': [{'book_id': 'other', 'content': '错误书籍'}]},
      }}), throwsFormatException);
  });
  test('preview follows supplied cursors to reach configured 20 reviews', () async {
    final requested = <String?>[];
    final (result, warning) = await QimaoReviewImport.loadBookPreview('123', 20, (cursor) async {
      requested.add(cursor);
      final start = requested.length * 5 - 5;
      return {'data': {
        if (cursor == null) 'evaluates_info': {'score': '8.9', 'eval_comment_count': 1310},
        'list': [for (var i = start; i < start + 5; i++) {'comment_id': '$i', 'content': '原创书评$i'}],
        'next_id': 'page-${requested.length}',
      }};
    }, interval: Duration.zero);
    expect(requested, [null, 'page-1', 'page-2', 'page-3']);
    expect(result.reviews.length, 20);
    expect(result.evaluation.commentCount, 1310);
    expect(warning, isNull);
  });
  test('preview stops on contradictory zero even with a continuation', () async {
    var calls = 0;
    final (result, warning) = await QimaoReviewImport.loadBookPreview('123', 2, (cursor) async {
      calls++;
      return {'data': {
        if (cursor == null) 'evaluates_info': {'eval_comment_count': 0},
        'list': [{'comment_id': '$calls', 'content': '原创书评$calls'}],
        if (cursor == null) 'next_id': 'real-next',
      }};
    }, interval: Duration.zero);
    expect(calls, 1);
    expect(result.reviews.single.id, '1');
    expect(result.evaluation.commentCount, 0);
    expect(result.sourceExhausted, isFalse);
    expect(warning, contains('冲突'));
  });

  test('preview preserves valid rows but does not verify malformed or contradictory terminal pages', () async {
    final (gap, gapWarning) = await QimaoReviewImport.loadBookPreview('123', 20, (_) async =>
      {'data': {'evaluates_info': {'eval_comment_count': 10},
        'comment_list': [{'comment_id': '1', 'content': '原创书评'}]}},
      interval: Duration.zero);
    expect(gap.reviews.length, 1);
    expect(gap.sourceExhausted, isFalse);
    expect(gapWarning, contains('低于'));
    final (invalid, warning) = await QimaoReviewImport.loadBookPreview('123', 1, (_) async =>
      {'data': {'list': [{'comment_id': '1', 'content': '原创书评'}, null]}},
      interval: Duration.zero);
    expect(invalid.reviews.length, 1);
    expect(warning, isNotNull);
  });

  test('preview flags a repeated cursor even when the last page reaches the target', () async {
    var calls = 0;
    final (result, warning) = await QimaoReviewImport.loadBookPreview('123', 2, (_) async {
      calls++;
      return {'data': {'list': [{'comment_id': '$calls', 'content': '原创书评$calls'}],
        'next_id': 'same'}};
    }, interval: Duration.zero);
    expect(calls, 2);
    expect(result.reviews.length, 2);
    expect(warning, contains('重复'));
    expect(result.sourceExhausted, isFalse);
  });

  test('Qimao preview counts rating-only rows against the same request cap', () async {
    final requested = <String?>[];
    var page = 0;
    final (result, warning) = await QimaoReviewImport.loadBookPreview('123', 3, (cursor) async {
      requested.add(cursor);
      page++;
      return {'data': {
        if (page == 1) 'evaluates_info': {'eval_comment_count': 10},
        'next_id': 'cursor-$page',
        'list': page == 1
          ? [
              {'comment_id': 'text', 'content': '原创书评'},
              {'comment_id': 'rating', 'content': '', 'eval_rating': 2},
            ]
          : [
              {'comment_id': 'third', 'content': '另一条原创书评'},
              {'comment_id': 'fourth', 'content': '第四条原创书评'},
            ],
      }};
    }, interval: Duration.zero);
    expect(requested, [null, 'cursor-1']);
    expect(result.reviews.length, 3);
    expect(result.reviews.where((r) => r.isRatingOnly).length, 1);
    expect(warning, isNull);
  });

  test('preview retains valid first page and explains missing continuation', () async {
    final (result, warning) = await QimaoReviewImport.loadBookPreview('123', 20, (_) async =>
      {'data': {'evaluates_info': {'eval_comment_count': 1310}, 'list': [
        {'comment_id': '1', 'content': '原创书评'},
      ]}}, interval: Duration.zero);
    expect(result.reviews.length, 1);
    expect(warning, contains('未提供更多'));
  });
  test('explicit multi-page import deduplicates and exports 20 provided reviews without inventing continuation', () {
    final pages = [for (var p = 0; p < 4; p++) {'data': {
      'book_id': '123',
      if (p == 0) 'evaluates_info': {'eval_comment_count': 1319},
      'list': [for (var i = p * 5; i < p * 5 + 5; i++) {'comment_id': '$i', 'content': '原创书评$i'}],
    }}];
    final root = {'bookId': '123', 'bookResponses': [...pages, pages.first]};
    final parsed = QimaoReviewImport.bookInput('123', root);
    expect(parsed.reviews.length, 20);
    expect(parsed.nextId, isNull);
    expect(parsed.evaluation.commentCount, 1319);
    final session = QimaoReviewImport.bundle(book, root);
    expect(session.toDownload(book).bookComplete, isFalse);
    final epub = buildDownloadEpub(book, {'c1': '原创正文'}, options: const DownloadEpubOptions(
      bookReviewLimit: 20, paragraphReviews: false, allowWithoutReviews: true), reviews: session.toDownload(book));
    expect(epub.bookReviewCount, 20);
    expect(() => QimaoReviewImport.bookInput('123', {...root, 'bookId': 'other'}), throwsFormatException);
  });

  test('preview does not retry source failure', () async {
    var requests = 0;
    final (result, warning) = await QimaoReviewImport.loadBookPreview('123', 20, (cursor) async {
      requests++;
      if (cursor != null) throw StateError('denied');
      return {'data': {'next_id': 'cursor', 'list': [{'comment_id': '1', 'content': '原创书评'}]}};
    }, interval: Duration.zero);
    expect(requests, 2);
    expect(result.reviews.length, 1);
    expect(warning, isNotNull);
  });

  test('explicit same-book image bundle stays attached to the review and exports locally', () {
    const png = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+a5XkAAAAASUVORK5CYII=';
    final root = {'bookId': '123', 'bookResponse': {'data': {
      'list': [{'comment_id': 'r1', 'content': '原创书评'}],
    }}, 'reviewImages': [{'reviewId': 'r1', 'images': [png]}]};
    final session = QimaoReviewImport.bundle(book, root);
    expect(session.reviewImages.length, 1);
    final output = buildDownloadEpub(book, {'c1': '原创正文'},
      options: const DownloadEpubOptions(paragraphReviews: false, allowWithoutReviews: true),
      reviews: session.toDownload(book));
    expect(output.bookImageCount, 1);
    expect(() => QimaoReviewImport.bundle(book, {...root, 'reviewImages': [
      {'reviewId': 'missing', 'images': [png]},
    ]}), throwsFormatException);
  });

  test('evaluation distribution keeps only valid source values', () {
    final evaluation = BookEvaluation.fromJson({
      'positive_percent': '86%', 'normal_percent': '11', 'negative_percent': '3',
      'eval_people_count': '1.3万人评价',
    });
    expect(evaluation.fields['好评率（来源值）'], '86');
    expect(evaluation.fields['中评率（来源值）'], '11');
    expect(evaluation.fields['差评率（来源值）'], '3');
    expect(evaluation.fields['评价人数'], '1.3万人评价');
    expect(BookEvaluation.fromJson({'negative_percent': '101'}).fields, isEmpty);
  });
  test('live fields retain IDs and ratings; identical text with distinct IDs survives', () {
    final parsed = QimaoReviewImport.book('123', {'data': {
      'evaluates_info': {'score': '9.5', 'eval_people_count': '1.3万人评价', 'eval_comment_count': '12590'},
      'next_id': '10@cursor',
      'list': [for (final id in ['100', '101', '100']) {
        'comment_id': id, 'content': '原创短评', 'nickname': '测试',
        'like_count': '0', 'eval_rating': '2', 'comment_time': '05-30 广东',
        'last_reply_time': '1770000000',
      }],
    }});
    expect(parsed.reviews.map((r) => r.id), ['100', '101']);
    expect(parsed.reviews.first.nickname, '测试');
    expect(parsed.reviews.first.rating, 2);
    expect(parsed.reviews.first.likes, 0);
    expect(parsed.reviews.first.time, isNull);
    expect(parsed.evaluation.peopleCount, isNull);
    expect(parsed.evaluation.fields['评价人数'], '1.3万人评价');
    expect(parsed.nextId, '10@cursor');
  });
  test('only explicit timezone-bearing creation dates and valid IDs are accepted', () {
    final parsed = QimaoReviewImport.book('123', {'data': {'list': [
      {'comment_id': 123, 'content': '原创书评', 'comment_time': '2026-12-01T08:00:00+08:00'},
      {'comment_id': 'other', 'content': '原创书评', 'comment_time': '12-01',
        'last_reply_time': '2026-12-01T00:00:00Z'},
      {'comment_id': {'invalid': true}, 'content': '错误身份'},
    ]}});
    expect(parsed.reviews.map((r) => r.id), ['123', 'other']);
    expect(parsed.reviews.first.time, DateTime.utc(2026, 12, 1));
    expect(parsed.reviews.last.time, isNull);
    expect(parsed.skippedRows, 1);
  });

  test('subsequent pages can omit evaluation statistics', () {
    final parsed = QimaoReviewImport.book('123', {'data': {'list': [], 'next_id': ''}});
    expect(parsed.evaluation.fields, isEmpty);
    expect(parsed.nextId, isNull);
    expect(() => QimaoReviewImport.book('123', {'errors': {'code': '44010102'}}), throwsFormatException);
  });
  test('paragraph continuation accepts top-level list', () {
    final parsed = QimaoReviewImport.paragraph(book: book, chapterId: 'c1', paragraphId: 'real-id',
      anchor: ReviewAnchor(index: 0, text: '原创正文'), root: {'data': {
        'comment_count': '3', 'comment_list': [{'comment_id': '9', 'content': '原创段评', 'nickname': '测试'}],
      }});
    expect(parsed.reportedCount, 3);
    expect(parsed.reviews.single.id, '9');
  });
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
