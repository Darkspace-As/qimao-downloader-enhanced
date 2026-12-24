import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/enhanced/download/download_epub.dart';
import 'package:swiftcat_downloader/enhanced/download/qimao_review_client.dart';
import 'package:swiftcat_downloader/enhanced/download/review_network_error.dart';
import 'package:swiftcat_downloader/enhanced/download/qimao_review_collector.dart';
import 'package:swiftcat_downloader/enhanced/download/qimao_review_data.dart';
import 'package:swiftcat_downloader/enhanced/download/review_checkpoint.dart';
import 'package:swiftcat_downloader/models/book.dart';

class PagesAdapter implements HttpClientAdapter {
  PagesAdapter(this.pages);
  final List<Map<String, dynamic>> pages;
  final requests = <RequestOptions>[];
  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream,
      Future<void>? cancelFuture) async {
    requests.add(options);
    return ResponseBody.fromString(jsonEncode(pages[requests.length - 1]), 200);
  }
  @override
  void close({bool force = false}) {}
}

Map<String, dynamic> normalPage() => {'data': {
  'evaluates_info': {'score': '8.9', 'eval_people_count': '7人评价', 'eval_comment_count': 7},
  'list': [for (var i = 1; i <= 5; i++) {'comment_id': '$i', 'content': '原创普通书评$i'}],
  'fold_data': {'is_have': '1'},
}};
Map<String, dynamic> votesPage() => {'data': {
  'comment_list': [{'comment_id': 'v1', 'content': '', 'eval_rating': '1'}],
  'next_id': '1796_2655/+==',
}};
Map<String, dynamic> textPage() => {'data': {
  'comment_list': [
    {'comment_id': '6', 'content': '原创折叠短评', 'eval_rating': '2'},
    {'comment_id': '6', 'content': '原创折叠短评', 'eval_rating': '2'},
  ],
}};

void main() {
  for (final sort in ['0', '1']) {
    test('normal order $sort and folded order 1 use the correct endpoint parameters', () async {
      final adapter = PagesAdapter([normalPage(), votesPage(), textPage()]);
      final client = QimaoReviewClient(transport: Dio()..httpClientAdapter = adapter);
      final (preview, warning) = await QimaoReviewImport.loadBookPreview('123', 20,
        (cursor) => client.fetchBook('123', nextId: cursor, sort: sort), interval: Duration.zero);
      expect(adapter.requests.map((r) => r.queryParameters['sort']), [sort, '1', '1']);
      expect(adapter.requests.last.queryParameters['next_id'], '1796_2655/+==');
      expect(preview.reviews.length, 7);
      expect(warning, isNull);
    });
  }

  test('only known folded parameter error is classified as local, other errors stop', () async {
    for (final code in ['44010102', '44010103']) {
      final adapter = PagesAdapter([{'data': null, 'errors': {'code': code, 'details': 'private diagnostic text'}}]);
      final client = QimaoReviewClient(transport: Dio()..httpClientAdapter = adapter);
      await expectLater(client.fetchBook('123', nextId: QimaoBookPaging.folded(null), sort: '0'),
        code == '44010102' ? throwsA(isA<FoldedReviewParameterException>()) : throwsA(isA<ReviewNetworkException>().having((e)=>e.kind,'kind',ReviewNetworkKind.sourceRejected)));
      expect(adapter.requests.length, 1);
    }
  });

  test('six written reviews plus fourteen real votes fill twenty slots and export', () async {
    final normal = normalPage();
    normal['data']['evaluates_info']['eval_comment_count'] = 36;
    final folded = {'data': {'comment_list': [
      {'comment_id': '6', 'content': '原创折叠短评', 'eval_rating': 2},
      for (var i = 0; i < 30; i++) {'comment_id': 'vote-$i', 'content': '', 'eval_rating': i % 3 + 1, 'like_count': 0},
    ]}};
    final adapter = PagesAdapter([normal, folded]);
    final client = QimaoReviewClient(transport: Dio()..httpClientAdapter = adapter);
    final book = Book(bookId: '123', title: '原创', author: '测试', intro: '',
      wordsNum: 1, tags: '', imgUrl: '', catalog: [BookChapter(id: 'c1', title: '第一章', sort: 1)]);
    const setting = DownloadEpubOptions(authorizedOnlineReviews: true, bookReviewLimit: 20, paragraphReviews: false);
    final collector = QimaoReviewCollector(minimumInterval: Duration.zero,
      bookPage: (id, cursor, _) => client.fetchBook(id, nextId: cursor),
      bubbles: (_, _, _) async => throw StateError('unexpected'),
      paragraphPage: (_, _, _, _, _) async => throw StateError('unexpected'));
    final data = await collector.collect(book, {'c1': '原创正文'}, setting, null);
    expect(data.bookComplete, isTrue);
    expect(data.reviews.length, 20);
    expect(data.reviews.where((r) => r.isRatingOnly).length, 14);
    expect(data.reviews.take(6).every((r) => !r.isRatingOnly), isTrue);
    expect(data.reviews.where((r) => r.isRatingOnly).every((r) => r.body == null), isTrue);
    final result = buildDownloadEpub(book, {'c1': '原创正文'}, options: setting, reviews: data);
    expect(result.bookReviewCount, 20);
    expect(result.bookTextCount, 6);
    expect(result.bookRatingOnlyCount, 14);
  });

  test('verified folded terminal page completes six texts below requested twenty', () async {
    final adapter = PagesAdapter([normalPage(), votesPage(), textPage()]);
    final client = QimaoReviewClient(transport: Dio()..httpClientAdapter = adapter);
    final (preview, warning) = await QimaoReviewImport.loadBookPreview('123', 20,
      (cursor) => client.fetchBook('123', nextId: cursor), interval: Duration.zero);
    expect(preview.reviews.length, 7);
    expect(preview.reviews.where((r) => r.isRatingOnly).length, 1);
    expect(preview.sourceExhausted, isTrue);
    expect(warning, isNull);
    final adapter2 = PagesAdapter([normalPage(), votesPage(), textPage()]);
    final client2 = QimaoReviewClient(transport: Dio()..httpClientAdapter = adapter2);
    final events = <Map<String, Object?>>[];
    final collector = QimaoReviewCollector(minimumInterval: Duration.zero,
      onMetrics: events.add,
      bookPage: (id, cursor, _) => client2.fetchBook(id, nextId: cursor),
      bubbles: (_, _, _) async => throw StateError('unexpected'),
      paragraphPage: (_, _, _, _, _) async => throw StateError('unexpected'));
    final book = Book(bookId: '123', title: '原创', author: '测试', intro: '',
      wordsNum: 1, tags: '', imgUrl: '', catalog: []);
    final result = await collector.collect(book, {}, const DownloadEpubOptions(
      authorizedOnlineReviews: true, bookReviewLimit: 20, paragraphReviews: false), null);
    expect(result.reviews.length, 7);
    expect(result.reviews.map((r) => r.id), preview.inSourceOrder.map((r) => r.id));
    expect(result.reviews[5].isRatingOnly, isTrue);
    expect(result.reviews.last.id, '6');
    expect(QimaoReviewImport.selectBookEvaluations(result.reviews, limit: 20).last.isRatingOnly, isTrue);
    expect(result.bookComplete, isTrue);
    expect(events.last['bookCompletion'], 'source');
  });

  test('fresh page limit permits explicit resume past cached prefix without extra network requests', () async {
    await ReviewCheckpoint.clearAll();
    addTearDown(ReviewCheckpoint.clearAll);
    final adapter = PagesAdapter([normalPage(), votesPage(), textPage()]);
    final client = QimaoReviewClient(transport: Dio()..httpClientAdapter = adapter);
    final book = Book(bookId: '123', title: '原创', author: '测试', intro: '',
      wordsNum: 1, tags: '', imgUrl: '', catalog: []);
    const options = DownloadEpubOptions(authorizedOnlineReviews: true, bookReviewLimit: 20, paragraphReviews: false);
    QimaoReviewCollector make() => QimaoReviewCollector(useCheckpoints: true, maxPagesPerScope: 1,
      minimumInterval: Duration.zero,
      bookPage: (id, cursor, _) => client.fetchBook(id, nextId: cursor),
      bubbles: (_, _, _) async => throw StateError('unexpected'),
      paragraphPage: (_, _, _, _, _) async => throw StateError('unexpected'));
    final first = await make().collect(book, {}, options, null);
    expect(first.bookComplete, isFalse);
    expect(adapter.requests.length, 1);
    final second = await make().collect(book, {}, options, null);
    expect(second.bookComplete, isFalse);
    expect(adapter.requests.length, 2);
    final third = await make().collect(book, {}, options, null);
    expect(third.bookComplete, isTrue);
    expect(third.reviews.length, 7);
    expect(adapter.requests.length, 3);
  });

  test('a folded vote fills the sixth slot without requesting a seventh row', () async {
    final adapter = PagesAdapter([normalPage(), votesPage(), textPage()]);
    final client = QimaoReviewClient(transport: Dio()..httpClientAdapter = adapter);
    final (result, warning) = await QimaoReviewImport.loadBookPreview('123', 6,
      (cursor) => client.fetchBook('123', nextId: cursor), interval: Duration.zero);
    expect(result.reviews.map((r) => r.id), ['1', '2', '3', '4', '5', 'v1']);
    expect(result.reviews.last.isRatingOnly, isTrue);
    expect(result.sourceExhausted, isFalse);
    expect(adapter.requests, hasLength(2));
    expect(warning, isNull);
  });

  test('a seventh slot follows the folded cursor to the sixth text', () async {
    final adapter = PagesAdapter([normalPage(), votesPage(), textPage()]);
    final client = QimaoReviewClient(transport: Dio()..httpClientAdapter = adapter);
    final (result, warning) = await QimaoReviewImport.loadBookPreview('123', 7,
      (cursor) => client.fetchBook('123', nextId: cursor), interval: Duration.zero);
    expect(result.reviews.map((r) => r.id), ['1', '2', '3', '4', '5', '6', 'v1']);
    expect(result.ratingOnlyRows, 1);
    expect(result.reviews[5].rating, 2);
    expect(warning, isNull);
    expect(adapter.requests.map((r) => r.path), [
      'https://api-cmnt.wtzw.com/api/v2/community/book-evaluates',
      'https://api-cmnt.wtzw.com/api/v2/book-comment/fold-list',
      'https://api-cmnt.wtzw.com/api/v2/book-comment/fold-list',
    ]);
    expect(adapter.requests[1].queryParameters.containsKey('next_id'), isFalse);
    expect(adapter.requests[2].queryParameters['next_id'], '1796_2655/+==');
    expect(adapter.requests[2].queryParameters['tag_id'], '1');
    expect(adapter.requests[2].queryParameters['sort'], '1');
    expect(adapter.requests[1].headers['app-version'], '80400');
    expect(adapter.requests[1].headers['sign'], isNotEmpty);
  });

  test('normal cursor takes priority; invalid cursor cannot silently switch source', () {
    final root = normalPage();
    (root['data'] as Map)['next_id'] = 'normal-next';
    expect(QimaoReviewImport.book('123', root).nextId, 'normal-next');
    (root['data'] as Map)['next_id'] = [];
    final result = QimaoReviewImport.book('123', root);
    expect(result.cursorInvalid, isTrue);
    expect(result.nextId, isNull);
    final votes = QimaoReviewImport.book('123', votesPage());
    expect(votes.ratingOnlyRows, 1);
    expect(votes.skippedRows, 0);
    expect(votes.reviews, isEmpty);
  });

  test('folded continuation survives checkpoint restart without trusting legacy book cache', () async {
    await ReviewCheckpoint.clearAll();
    addTearDown(ReviewCheckpoint.clearAll);
    final key = ReviewCheckpoint.pageKey(['chapter-scoped-v2', '123', 'latest']);
    final old = await ReviewCheckpoint.open(key);
    await old.savePage(ReviewCheckpoint.pageKey(['book', null]), {'data': {
      'list': [{'comment_id': 'stale', 'content': '旧缓存缺少折叠提示'}],
    }});
    final book = Book(bookId: '123', title: '原创测试', author: '测试', intro: '',
      wordsNum: 10, tags: '', imgUrl: '', catalog: []);
    const options = DownloadEpubOptions(authorizedOnlineReviews: true,
      paragraphReviews: false, bookReviewLimit: 7, allowWithoutReviews: true);
    final adapter = PagesAdapter([normalPage(), votesPage(), textPage()]);
    final client = QimaoReviewClient(transport: Dio()..httpClientAdapter = adapter);
    QimaoReviewCollector collector(int budget) => QimaoReviewCollector(
      useCheckpoints: true, maxRequests: budget, minimumInterval: Duration.zero,
      bookPage: (id, cursor, sort) => client.fetchBook(id, nextId: cursor),
      bubbles: (_, _, _) async => throw StateError('unexpected bubbles'),
      paragraphPage: (_, _, _, _, _) async => throw StateError('unexpected paragraphs'));
    final first = await collector(2).collect(book, {}, options, null);
    expect(first.reviews.length, 6);
    expect(first.bookComplete, isFalse);
    expect(adapter.requests.length, 2);
    final resumed = await collector(2).collect(book, {}, options, null);
    expect(adapter.requests.length, 3);
    expect(resumed.reviews.length, 7);
    expect(resumed.bookComplete, isTrue);
    expect(resumed.reviews.any((r) => r.id == 'stale'), isFalse);
  });
}
