import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/enhanced/download/fanqie_service_client.dart';
import 'package:swiftcat_downloader/enhanced/download/download_epub.dart';
import 'package:swiftcat_downloader/enhanced/download/fanqie_book_review_page.dart';

void main() {
  Future<Map<String,dynamic>> fixture(String path, Map<String,String> query) async => switch(path){
    '/api/detail'=>{'book_id':'123','book_name':'原创','author':'作者'},
    '/api/book'=>{'book_id':'123','total':1,'has_more':false,
      'chapters':[{'item_id':'456','title':'第一章'}]},
    '/api/chapter'=>{'book_id':'123','item_id':'456','content':'原创正文',
      'completeness':'website_visible_content'},
    '/api/comment'=>{'book_id':'123','scope':'book_reviews','has_more':false,
      'comments':[{'comment_id':'r','score':2}]},
    _=>throw StateError('unexpected request'),
  };

  for(final phase in ['restore','network','checkpoint','verified','notes']){
    test('pause during $phase finishes at most the current validated chapter and never publishes',() async {
      var paused=false, saves=0, verified=0, requests=0;
      final statuses=<String>[];
      final service=FanqieServiceClient((path,query)async{
        if(path=='/api/chapter'){
          requests++;
          if(phase=='network')paused=true;
        }
        return fixture(path,query);
      },interval:Duration.zero,paragraphSource:(book,chapters)async{
        paused=true;
        throw Exception('late failure');
      });
      final book=await service.detail('123');
      await expectLater(service.download(book,1,1,reviewLimit:0,includeParagraphs:true,
        restore:(_)async{if(phase=='restore'){paused=true;return '旧正文';}return null;},
        checkpoint:(_,_)async{saves++;if(phase=='checkpoint')paused=true;},
        onVerified:(_)async{verified++;if(phase=='verified')paused=true;},
        cancelled:()=>paused,onStatus:statuses.add),throwsA(isA<FanqiePaused>()));
      expect(requests,phase=='restore'?0:1);
      expect(saves,requests);
      expect(verified,saves);
      expect(statuses.where((s)=>s.startsWith('已核对正文')),hasLength(phase=='notes'?1:0));
    });
  }

  for(final missing in [false,true]){
    test('whole-book partial export retains verified body and rating on notes failure (missing=$missing)',() async {
      final client=FanqieServiceClient(fixture,interval:Duration.zero,
        paragraphSource:missing?null:(_,_)async=>throw Exception('private-data'));
      final bundle=await client.download(await client.detail('123'),1,1,
        reviewLimit:1,includeParagraphs:true);
      expect(bundle.paragraphsComplete,isFalse);
      expect(bundle.chapters.values.single,'原创正文');
      expect(bundle.reviewMetrics['paragraphCompletion'],missing?'unavailable':'source_error');
      expect(bundle.sourceWarnings.join(),isNot(contains('private-data')));
      final publication=bundle.exportEpub(const DownloadEpubOptions(
        bookReviews:true,paragraphReviews:true,allowWithoutReviews:true),1,1);
      expect(publication.bookRatingOnlyCount,1);
      expect(publication.paragraphReviewCount,0);
      expect(publication.warnings,contains(contains('段评')));
    });
  }

  test('surplus identities are checked without displacing a rating or requesting another page', () async {
    for (final conflict in [false, true]) {
      var calls = 0;
      final client = FanqieServiceClient((path, query) async {
        calls++;
        return {'book_id':'123','scope':'book_reviews','has_more':true,
          'cursor':'next','total':2,'comments':[
            {'comment_id':'a','score':2},
            {'comment_id':'b','text':'乙'},
            {'comment_id':'b','text':conflict ? '另一个版本' : '乙'},
          ]};
      });
      final result = await client.previewBookReviews('123',1);
      expect(result.rows.single['id'],'a');
      expect(result.ratingCount,1);
      expect(result.received,3);
      expect(result.duplicates,conflict ? 0 : 1);
      expect(result.rejected,conflict ? 1 : 0);
      expect(result.stopReason,conflict ? 'identity_conflict' : 'target');
      expect(calls,1);
    }
  });

  test('a failed request after revocation does not return saved preview rows', () async {
    var cancelled = false;
    final client = FanqieServiceClient((path, query) async {
      if (query.containsKey('cursor')) {
        cancelled = true;
        throw StateError('unavailable');
      }
      return {'book_id':'123','scope':'book_reviews','has_more':true,
        'cursor':'next','comments':[{'comment_id':'a','score':2}]};
    });
    await expectLater(client.previewBookReviews('123',2,interval:Duration.zero,
      cancelled:()=>cancelled),throwsA(isA<FanqiePaused>()));
  });

  test('public search uses online metadata without a service and rejects local index fallback', () async {
    final urls = <Uri>[];
    final service = FanqieServiceClient.publicMetadata(fetch: (uri) async {
      urls.add(uri);
      if (uri.host == 'novel.snssdk.com') {
        return '{"code":0,"data":{"ret_data":[{"book_id":"123","book_name":"原创书名","author":"作者"}]}}';
      }
      if (uri.path == '/page/123') {
        return '<script>window.__INITIAL_STATE__={"page":{"bookId":"123","bookName":"原创书名","author":"作者"}};</script>';
      }
      if (uri.path == '/api/reader/directory/detail') {
        return '{"code":0,"data":{"chapterListWithVolume":[[{"itemId":"456","title":"第一章"}]],"volumeNameList":["正文"]}}';
      }
      throw StateError('unexpected URL');
    });
    final results = await service.search('原创');
    expect(results.single.id, '123');
    expect(urls.single.queryParameters['q'], '原创');
    expect((await service.detail('123')).catalog.single.id, '456');
    await expectLater(service.read('/api/chapter', {}), throwsFormatException);
    final local = FanqieServiceClient((_, _) async => {'source':'local_index','results':[]});
    await expectLater(local.search('原创'), throwsFormatException);
  });
  test('only own HTTPS or loopback HTTP service', () {
    expect(FanqieServiceClient.validateBase('http://127.0.0.1:5000').port, 5000);
    expect(() => FanqieServiceClient.validateBase('http://example.com'), throwsFormatException);
    expect(() => FanqieServiceClient.validateBase('https://a:b@example.com'), throwsFormatException);
  });
  test('nested review capture requires stable IDs, preserves full text and never invents pagination', () {
    final page = FanqieBookReviewPage.parse({'book_id': '123', 'scope': 'book_reviews',
      'data': {'data_list': [
        {'comment_id': 'r1', 'comment': {'common': {'content': {'text': '原创完整书评'},
          'user_info': {'base_info': {'user_name': '原创读者'}}}}},
        {'comment': {'common': {'content': {'text': '没有稳定 ID'}}}},
      ]}}, '123');
    expect(page.rows.single['body'], '原创完整书评');
    expect(page.rows.single['nickname'], '原创读者');
    expect(page.rejected, 1);
    expect(page.hasMore, isNull);
    expect(page.cursor, isNull);
    expect(() => FanqieBookReviewPage.parse({'book_id': '456', 'scope': 'book_reviews',
      'comments': []}, '123'), throwsFormatException);
  });

  test('nested metadata accepts only explicit dates and stable scoped records', () {
    final page = FanqieBookReviewPage.parse({'book_id': '123', 'scope': 'book_reviews',
      'comments': [
        {'comment_id': 42, 'text': '原创书评', 'like_count': '0',
          'created_at': '2026-12-01T08:30:00+08:00'},
        {'comment_id': 'unknown-time', 'text': '原创书评', 'created_at': '12-01',
          'last_reply_time': '2026-12-01T08:30:00Z'},
        {'comment_id': 'preview', 'text': '截断内容', 'content_complete': false},
        {'comment_id': {'invalid': true}, 'text': '无有效身份'},
        {'comment_id': 'control', 'text': '坏\u0000内容'},
      ]}, '123');
    expect(page.rows.length, 2);
    expect(page.rows.first['id'], '42');
    expect(page.rows.first['likes'], 0);
    expect(page.rows.first['time'], '2026-12-01T00:30:00.000Z');
    expect(page.rows.last['time'], isNull);
    expect(page.rejected, 3);
    expect(() => FanqieBookReviewPage.parse({'book_id': '123', 'scope': 'book_reviews',
      'comments': [{'book_id': 'other', 'comment_id': 'x', 'text': '错误书籍'}]}, '123'),
      throwsFormatException);
  });

  test('replayed review with changed likes is counted once and first snapshot is retained', () async {
    var calls = 0;
    final service = FanqieServiceClient((_, _) async {
      calls++;
      return {'book_id': '123', 'scope': 'book_reviews', 'has_more': calls == 1,
        if (calls == 1) 'cursor': 'next',
        'comments': [{'comment_id': 'same', 'text': '原创书评', 'like_count': calls}]};
    });
    final report = await service.previewBookReviews('123', 2, interval: Duration.zero);
    expect(report.rows.length, 1);
    expect(report.duplicates, 1);
    expect(report.rows.single['likes'], 1);
    expect(report.stopReason, 'source_end');
  });

  test('documented read-only service contract exports genuine book reviews', () async {
    final service = FanqieServiceClient((path, query) async {
      switch (path) {
        case '/api/detail': return {'book_id': '123', 'book_name': '原创', 'author': '作者'};
        case '/api/book': return {'book_id': '123', 'total': 1, 'has_more': false,
          'chapters': [{'item_id': '456', 'title': '第一章'}]};
        case '/api/chapter': return {'book_id': '123', 'item_id': '456', 'content': '原创正文',
          'completeness': 'website_visible_content'};
        case '/api/comment': return {'book_id': '123', 'scope': 'book_reviews', 'has_more': false,
          'comments': [{'comment_id': 'r1', 'text': '原创评价', 'score': 5, 'like_count': 1}]};
        default: throw StateError('unexpected route');
      }
    });
    final book = await service.detail('123');
    final bundle = await service.download(book, 1, 1, reviewLimit: 20);
    expect(bundle.websiteVisible, isTrue);
    expect(bundle.bookReviewsComplete, isTrue);
    final result = bundle.exportEpub(const DownloadEpubOptions(), 1, 1);
    expect(result.bookReviewCount, 1);
    expect(result.bookTextCount, 1);
    expect(result.bookRatingOnlyCount, 0);
  });

  test('standalone review experiment never requests body and prioritizes actual text', () async {
    final requests = <String?>[];
    final service = FanqieServiceClient((path, query) async {
      expect(path, '/api/comment');
      requests.add(query['cursor']);
      return {'book_id': '123', 'scope': 'book_reviews', 'has_more': requests.length == 1,
        if (requests.length == 1) 'cursor': 'actual-next',
        'comments': requests.length == 1
          ? [{'comment_id': 'v', 'text': '', 'score': 1}]
          : [{'comment_id': 'r', 'text': '原创文字评价'}]};
    });
    final report = await service.previewBookReviews('123', 2, interval: Duration.zero);
    expect(requests, [null, 'actual-next']);
    expect(report.textCount, 1);
    expect(report.ratingCount, 1);
    expect(report.rows.first['id'], 'r');
    expect(report.stopReason, 'source_end');
    expect(report.complete, isTrue);
  });

  test('standalone experiment keeps prior valid rows and stops on source refusal', () async {
    var calls = 0;
    final service = FanqieServiceClient((path, query) async {
      expect(path, '/api/comment');
      if (++calls > 1) throw StateError('source refused');
      return {'book_id': '123', 'scope': 'book_reviews', 'has_more': true,
        'cursor': 'next', 'comments': [{'comment_id': 'r', 'text': '原创书评'}]};
    });
    final report = await service.previewBookReviews('123', 20, interval: Duration.zero);
    expect(calls, 2);
    expect(report.rows.length, 1);
    expect(report.stopReason, 'source_error');
    expect(report.complete, isFalse);
  });

  test('Fanqie request budget counts text and rating-only rows together', () async {
    final counts = <String>[];
    var page = 0;
    final service = FanqieServiceClient((_, query) async {
      counts.add(query['count']!);
      page++;
      return {'book_id': '123', 'scope': 'book_reviews', 'has_more': true,
        'cursor': 'cursor-$page',
        'comments': page == 1
          ? [
              {'comment_id': 'text', 'text': '原创书评'},
              {'comment_id': 'rating', 'text': '', 'score': 2},
            ]
          : [
              {'comment_id': 'third', 'text': '另一条原创书评'},
              {'comment_id': 'fourth', 'text': '第四条原创书评'},
            ]};
    });
    final report = await service.previewBookReviews('123', 3, interval: Duration.zero);
    expect(counts, ['3', '1']);
    expect(report.rows.length, 3);
    expect(report.textCount, 2);
    expect(report.ratingCount, 1);
    expect(report.stopReason, 'target');
    expect(report.complete, isTrue);
  });

  test('rating-only overflow cannot displace earlier votes or trigger another request', () async {
    var calls = 0;
    final service = FanqieServiceClient((_, query) async {
      calls++;
      expect(query['count'], '2');
      return {'book_id': '123', 'scope': 'book_reviews', 'has_more': true, 'cursor': 'next',
        'comments': [
          for (var i = 0; i < 5; i++) {'comment_id': 'v$i', 'score': 2},
          {'comment_id': 'later', 'text': '后来文字'},
        ]};
    });
    final report = await service.previewBookReviews('123', 2, interval: Duration.zero);
    expect(calls, 1);
    expect(report.received, 6);
    expect(report.rows.map((r) => r['id']), ['v0', 'v1']);
    expect(report.ratingCount, 2);
    expect(report.stopReason, 'target');
  });

  test('lower export limit still selects the first accepted rating after text-first preview', () async {
    final service = FanqieServiceClient((path, _) async => switch (path) {
      '/api/detail' => {'book_id': '123', 'book_name': '原创', 'author': '作者'},
      '/api/book' => {'book_id': '123', 'total': 1, 'has_more': false,
        'chapters': [{'item_id': '456', 'title': '第一章'}]},
      '/api/chapter' => {'book_id': '123', 'item_id': '456', 'content': '原创正文',
        'completeness': 'website_visible_content'},
      '/api/comment' => {'book_id': '123', 'scope': 'book_reviews', 'has_more': false,
        'comments': [{'comment_id': 'v', 'score': 1}, {'comment_id': 't', 'text': '后来'}]},
      _ => throw StateError('unexpected route'),
    });
    final preview = await service.previewBookReviews('123', 2, interval: Duration.zero);
    expect(preview.rows.map((r) => r['id']), ['t', 'v']);
    final bundle = await service.download(await service.detail('123'), 1, 1, reviewLimit: 2);
    expect(bundle.reviews.map((r) => r.id), ['v', 't']);
    final result = bundle.exportEpub(const DownloadEpubOptions(bookReviewLimit: 1), 1, 1);
    expect(result.bookRatingOnlyCount, 1);
    expect(result.bookTextCount, 0);
  });

  test('download retains accepted ratings on later request failure and exports them', () async {
    final statuses = <String>[], counts = <String>[];
    final service = FanqieServiceClient((path, query) async {
      switch (path) {
        case '/api/detail': return {'book_id': '123', 'book_name': '原创', 'author': '作者'};
        case '/api/book': return {'book_id': '123', 'total': 1, 'has_more': false,
          'chapters': [{'item_id': '456', 'title': '第一章'}]};
        case '/api/chapter': return {'book_id': '123', 'item_id': '456', 'content': '原创正文',
          'completeness': 'website_visible_content'};
        case '/api/comment':
          counts.add(query['count']!);
          if (counts.length > 1) throw StateError('PRIVATE');
          return {'book_id': '123', 'scope': 'book_reviews', 'has_more': true, 'cursor': 'next',
            'comments': [{'comment_id': 'r', 'score': 1}]};
        default: throw StateError('unexpected route');
      }
    });
    final book = await service.detail('123');
    final bundle = await service.download(book, 1, 1, reviewLimit: 2, onStatus: statuses.add);
    expect(counts, ['2', '1']);
    expect(bundle.reviewMetrics['bookReceived'], 1);
    expect(bundle.reviewMetrics['bookCollected'], 1);
    expect(bundle.reviewMetrics['bookCompletion'], 'source_error');
    expect(bundle.reviewMetrics['bookStopReason'], contains('失败'));
    expect(statuses, contains('正在获取书评 1/2'));
    expect(bundle.bookReviewsComplete, isFalse);
    expect(bundle.sourceWarnings.join(), contains('失败'));
    expect(bundle.sourceWarnings.join(), isNot(contains('PRIVATE')));
    final output = bundle.exportEpub(const DownloadEpubOptions(), 1, 1);
    expect(output.bookReviewCount, 1);
    expect(output.bookRatingOnlyCount, 1);
  });

  test('malformed rows, missing continuation and conflicting identities remain partial', () async {
    for (final (rows, reason) in [
      (<Object>[], 'missing_cursor'),
      (<Object>[42], 'invalid_rows'),
      (<Object>[{'comment_id': 'v', 'score': 1}, {'comment_id': 'v', 'score': 2}], 'identity_conflict'),
      (<Object>[{'comment_id': 'v', 'text': '甲'}, {'comment_id': 'v', 'text': '乙'}], 'identity_conflict'),
    ]) {
      final report = await FanqieServiceClient((_, _) async => {
        'book_id': '123', 'scope': 'book_reviews', 'has_more': rows.isEmpty,
        'cursor': [], 'comments': rows,
      }).previewBookReviews('123', 3, interval: Duration.zero);
      expect(report.stopReason, reason);
      expect(report.complete, isFalse);
      expect(report.rows.length, reason == 'identity_conflict' ? 1 : 0);
    }
  });

  test('Fanqie repeated cursors stop before a duplicate request', () async {
    var calls = 0;
    final service = FanqieServiceClient((_, _) async {
      calls++;
      return {'book_id': '123', 'scope': 'book_reviews', 'has_more': true,
        'cursor': 'same', 'comments': [{'comment_id': 'r$calls', 'text': '原创$calls'}]};
    });
    final report = await service.previewBookReviews('123', 10, interval: Duration.zero);
    expect(calls, 2);
    expect(report.rows.length, 2);
    expect(report.stopReason, 'repeated_cursor');
    expect(report.complete, isFalse);
  });

  test('declared evaluation totals detect gaps and contradictions without inventing rows', () async {
    FanqieServiceClient source(Object total, {bool more = false}) => FanqieServiceClient((_, _) async =>
      {'book_id': '123', 'scope': 'book_reviews', 'has_more': more, 'total': total,
        'comments': [{'comment_id': 'r', 'text': '原创书评'}]});
    final gap = await source(12).previewBookReviews('123', 20, interval: Duration.zero);
    expect(gap.rows.length, 1);
    expect(gap.reportedTotal, 12);
    expect(gap.stopReason, 'source_count_gap');
    expect(gap.complete, isFalse);
    final contradiction = await source(0).previewBookReviews('123', 1, interval: Duration.zero);
    expect(contradiction.rows.length, 1);
    expect(contradiction.stopReason, 'source_count_conflict');
    expect(contradiction.complete, isFalse);
    final malformed = await source('not-a-count').previewBookReviews('123', 20, interval: Duration.zero);
    expect(malformed.reportedTotal, isNull);
    expect(malformed.stopReason, 'source_count_conflict');
    final target = await source(12).previewBookReviews('123', 1, interval: Duration.zero);
    expect(target.complete, isTrue);
    expect(target.stopReason, 'target');
  });

  test('source total changing across pages preserves observations and stops', () async {
    var calls = 0;
    final service = FanqieServiceClient((_, _) async {
      calls++;
      return {'book_id': '123', 'scope': 'book_reviews', 'total': calls == 1 ? 5 : 6,
        'has_more': true, 'cursor': 'next-$calls',
        'comments': [{'comment_id': 'r$calls', 'text': '原创书评$calls'}]};
    });
    final report = await service.previewBookReviews('123', 20, interval: Duration.zero);
    expect(calls, 2);
    expect(report.rows.length, 2);
    expect(report.reportedTotal, 5);
    expect(report.stopReason, 'source_count_conflict');
    expect(report.complete, isFalse);
  });

  test('configured review limit bounds oversized pages and terminal metadata is not inferred', () async {
    var count = '';
    final service = FanqieServiceClient((path, query) async {
      switch (path) {
        case '/api/detail': return {'book_id': '123', 'book_name': '原创', 'author': '作者'};
        case '/api/book': return {'book_id': '123', 'total': 1, 'has_more': false,
          'chapters': [{'item_id': '456', 'title': '第一章'}]};
        case '/api/chapter': return {'book_id': '123', 'item_id': '456', 'content': '原创正文',
          'completeness': 'website_visible_content'};
        case '/api/comment':
          count = query['count']!;
          return {'book_id': '123', 'scope': 'book_reviews', 'comments': [
            for (var i = 0; i < 3; i++) {'comment_id': 'r$i', 'text': '原创评价$i'},
          ]};
        default: throw StateError('unexpected route');
      }
    });
    final book = await service.detail('123');
    final bounded = await service.download(book, 1, 1, reviewLimit: 2);
    expect(count, '2');
    expect(bounded.reviews.length, 2);
    expect(bounded.bookReviewsComplete, isTrue);
    final incomplete = await service.download(book, 1, 1, reviewLimit: 4);
    expect(incomplete.reviews.length, 3);
    expect(incomplete.bookReviewsComplete, isFalse);
  });
}
