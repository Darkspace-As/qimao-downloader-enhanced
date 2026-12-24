import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/enhanced/download/download_epub.dart';
import 'package:swiftcat_downloader/enhanced/download/qimao_review_collector.dart';
import 'package:swiftcat_downloader/enhanced/download/qimao_review_data.dart';
import 'package:swiftcat_downloader/enhanced/download/review_checkpoint.dart';
import 'package:swiftcat_downloader/enhanced/download/paragraph_coverage.dart';
import 'package:swiftcat_downloader/models/book.dart';
import 'package:swiftcat_downloader/enhanced/download/paragraph_collection_plan.dart';
import 'package:swiftcat_downloader/enhanced/reviews/review.dart';

const hash = '0123456789abcdef0123456789abcdef';
final book = Book(bookId: '123', title: '原创测试书', author: '测试作者',
  intro: '原创简介', wordsNum: 12, tags: '测试', imgUrl: '',
  catalog: [BookChapter(id: 'c1', title: '第一章', sort: 1, contentMd5: hash)]);
const chapters = {'c1': ' 原创正文 \n另一段\n重复\n重复'};
String pid(String line) => md5.convert(utf8.encode(line)).toString().substring(0, 8);
Map<String, dynamic> bubbleResponse(List<Map<String, dynamic>> values) => {
  'code': 0, 'data': {'chapters': [{'chapter_id': 'c1', 'bubbles': values}]}
};
Map<String, dynamic> bookPage(String? cursor, {bool repeated = false}) => {
  'code': 0, 'data': {
    if (cursor == null) 'evaluates_info': {'score': '9.5', 'eval_people_count': '1.3万人评价', 'eval_comment_count': 3},
    'list': [
      {'comment_id': 'b1', 'content': '原创书评一', 'like_count': 9},
      if (cursor != null) {'comment_id': 'b2', 'content': '原创书评二'},
    ],
    'next_id': cursor == null || repeated ? 'cursor-1' : '',
  }
};
Map<String, dynamic> paragraphPage(String? cursor) => {
  'data': cursor == null ? {
    'hot_zone': {'comment_list': [{'comment_id': 'p1', 'content': '原创段评一'}]},
    'time_zone': {'comment_count': 2, 'comment_list': [{'comment_id': 'p1', 'content': '原创段评一'}], 'next_id': 'p-next'},
  } : {
    'comment_list': [{'comment_id': 'p1', 'content': '原创段评一'}, {'comment_id': 'p2', 'content': '原创段评二'}],
    'next_id': '',
  }
};
const options = DownloadEpubOptions(authorizedOnlineReviews: true,
  bookReviewLimit: 2, paragraphReviewLimit: 2, allowWithoutReviews: true);
void main() {
  test('preview, collected rows and EPUB keep the same bounded mixed prefix', () async {
    var calls = 0;
    Future<Map<String, dynamic>> page(String? cursor) async {
      calls++;
      return {'data': {'next_id': 'more', 'list': [
        {'comment_id': 'v', 'content': '', 'eval_rating': 2},
        {'comment_id': 'v', 'content': '', 'eval_rating': 2},
        {'comment_id': 't', 'content': '先到'},
        {'comment_id': 'late', 'content': '后来', 'like_count': 900},
      ]}};
    }
    final (preview, warning) = await QimaoReviewImport.loadBookPreview('123', 2, page);
    expect(warning, isNull);
    const settings = DownloadEpubOptions(authorizedOnlineReviews: true, paragraphReviews: false, bookReviewLimit: 2);
    final data = await QimaoReviewCollector(minimumInterval: Duration.zero,
      bookPage: (_, cursor, _) => page(cursor),
      bubbles: (_, _, _) async => throw StateError('unexpected'),
      paragraphPage: (_, _, _, _, _) async => throw StateError('unexpected'))
        .collect(book, chapters, settings, null);
    expect(calls, 2);
    expect(data.bookComplete, isTrue);
    expect(preview.received, 4);
    expect(preview.reviews.map((r) => r.id), ['t', 'v']);
    expect(data.reviews.map((r) => r.id), ['v', 't']);
    expect(QimaoReviewImport.selectBookEvaluations(data.reviews, limit: 2).map((r) => r.id), ['t', 'v']);
    final result = buildDownloadEpub(book, chapters, options: settings, reviews: data);
    expect(result.bookReviewCount, 2);
    expect(result.bookTextCount, 1);
    expect(result.bookRatingOnlyCount, 1);
    final smaller = buildDownloadEpub(book, chapters, options: const DownloadEpubOptions(
      paragraphReviews: false, bookReviewLimit: 1), reviews: data);
    expect(smaller.bookRatingOnlyCount, 1);
    expect(smaller.bookTextCount, 0);
  });

  test('paragraph conflicts and contradictory totals preserve first rows without claiming completion', () async {
    for (final mode in ['same', 'changed', 'score', 'total', 'invalid', 'clean']) {
      var calls = 0;
      final collector = QimaoReviewCollector(minimumInterval: Duration.zero,
        bookPage: (_, _, _) async => bookPage(null),
        bubbles: (_, _, _) async => bubbleResponse([{'p': pid('另一段'), 'c': 2}]),
        paragraphPage: (_, _, _, cursor, _) async {
          calls++;
          return {'data': {
            'comment_count': mode == 'invalid' ? 'bad' : cursor != null && mode == 'total' ? 3 : 2,
            'comment_list': [
              {'comment_id': 'a', 'content': cursor != null && mode == 'changed' ? '改写' : '首条',
                'eval_rating': cursor != null && mode == 'score' ? 2 : 1},
              if (mode == 'same') {'comment_id': 'a', 'content': '冲突'},
              if (cursor != null || mode == 'same') {'comment_id': 'b', 'content': '另条'},
            ],
            if (cursor == null) 'next_id': 'next',
          }};
        });
      const settings = DownloadEpubOptions(authorizedOnlineReviews: true, bookReviews: false,
        paragraphReviewLimit: 2, allowWithoutReviews: true);
      final result = await collector.collect(book, chapters, settings, null);
      expect(result.paragraphComplete, mode == 'clean', reason: mode);
      expect(result.reviews.first.body, '首条');
      expect(result.reviews.first.rating, 1);
      expect(result.reviews.length, mode == 'invalid' ? 1 : 2);
      expect(calls, mode == 'invalid' || mode == 'same' ? 1 : 2);
      if (mode != 'clean') expect(result.sourceWarnings, isNotEmpty);
      expect(buildDownloadEpub(book, chapters, options: settings, reviews: result).paragraphReviewCount,
        result.reviews.length);
    }
  });

  test('preview and real collection flag inconsistent counts and changed ratings', () async {
    for (final (total, rating) in [(5, 1), ('bad', 1), (4, 3), (0, 1)]) {
      Future<Map<String, dynamic>> page(String? cursor) async => {'data': {
        'evaluates_info': {'eval_comment_count': cursor == null ? 4 : total},
        if (cursor == null) 'next_id': 'next',
        'list': [
          {'comment_id': 'v', 'content': '', 'eval_rating': cursor == null ? 1 : rating},
          if (cursor != null) {'comment_id': 't', 'content': '有效'},
        ],
      }};
      final (preview, warning) = await QimaoReviewImport.loadBookPreview('123', 2, page, interval: Duration.zero);
      expect(warning, isNotNull);
      expect(preview.evaluation.commentCount, 4);
      expect(preview.reviews.last.rating, 1);
      final data = await QimaoReviewCollector(minimumInterval: Duration.zero,
        bookPage: (_, cursor, _) => page(cursor),
        bubbles: (_, _, _) async => throw StateError('unexpected'),
        paragraphPage: (_, _, _, _, _) async => throw StateError('unexpected'))
          .collect(book, chapters, const DownloadEpubOptions(authorizedOnlineReviews: true,
            paragraphReviews: false, bookReviewLimit: 2), null);
      expect(data.bookComplete, isFalse);
      expect(data.sourceWarnings, contains(warning));
      expect(data.reviews.map((r) => r.id), ['v', 't']);
      expect(QimaoReviewImport.selectBookEvaluations(data.reviews, limit: 2).map((r) => r.id), ['t', 'v']);
      expect(data.reviews.first.rating, 1);
    }
  });

  test('terminal source total includes real rating records, not only written reviews', () async {
    final collector = QimaoReviewCollector(minimumInterval: Duration.zero,
      bookPage: (_, _, _) async => {'data': {'evaluates_info': {'score': '8.0',
        'eval_people_count': 2, 'eval_comment_count': 2}, 'list': [
          {'comment_id': 'text', 'content': '原创书评'},
          {'comment_id': 'rating', 'content': '', 'eval_rating': 2},
        ]}},
      bubbles: (_, _, _) async => throw StateError('unexpected'),
      paragraphPage: (_, _, _, _, _) async => throw StateError('unexpected'));
    final result = await collector.collect(book, chapters, const DownloadEpubOptions(
      authorizedOnlineReviews: true, paragraphReviews: false, bookReviewLimit: 20), null);
    expect(result.reviews.length, 2);
    expect(result.reviews.where((row) => row.isRatingOnly).length, 1);
    expect(result.bookComplete, isTrue);
  });

  test('book-only collection keeps valid rows but rejects contradictory terminal total', () async {
    final collector = QimaoReviewCollector(minimumInterval: Duration.zero,
      bookPage: (_, _, _) async => {'data': {'evaluates_info': {'eval_comment_count': 10},
        'comment_list': [{'comment_id': 'r1', 'content': '原创书评'}]}},
      bubbles: (_, _, _) async => throw StateError('unexpected paragraph request'),
      paragraphPage: (_, _, _, _, _) async => throw StateError('unexpected paragraph request'));
    final result = await collector.collect(book, chapters, const DownloadEpubOptions(
      authorizedOnlineReviews: true, paragraphReviews: false, bookReviewLimit: 20), null);
    expect(result.reviews.length, 1);
    expect(result.bookComplete, isFalse);
    expect(result.sourceWarnings.join('；'), contains('低于'));
  });
  test('RC23 default single collection uses 1000 requests and 30 minutes without an explicit override', () async {
    for(final count in [215,501]){
      final catalog=List.generate(count,(i)=>BookChapter(id:'c$i',title:'原创章$i',sort:i+1,contentMd5:hash));
      final target=book.copyWith(catalog:catalog);
      final text={for(final c in catalog)c.id:'原创正文'};
      var requests=0;
      final events=<Map<String,Object?>>[];
      final collector=QimaoReviewCollector(minimumInterval:Duration.zero,onMetrics:events.add,
        bookPage:(_,_,_) async {requests++;return {'data':{'evaluates_info':{'score':'8.0','eval_people_count':0,'eval_comment_count':0},'list':[]}};},
        bubbles:(_,chapter,_) async {
          requests++;
          return {'data':{'chapters':[{'chapter_id':chapter,'bubbles':[{'p':pid('原创正文'),'c':1}]}]}};
        },
        paragraphPage:(_,chapter,_,_,_) async {
          requests++;
          return {'data':{'time_zone':{'comment_list':[{'comment_id':'r-$chapter','content':'原创评论'}]}}};
        });
      expect(collector.maxRequests,1000);
      expect(collector.timeBudget,const Duration(minutes:30));
      final result=await collector.collect(target,text,const DownloadEpubOptions(bookReviews:false,
        authorizedOnlineReviews:true,paragraphReviewLimit:1,allowWithoutReviews:true,collectionPlan:null),null);
      expect(requests,count==215?431:1000);
      expect(result.paragraphComplete,count==215);
      expect(result.reviews.length,count==215?215:499);
      expect(events.last['requestLimit'],1000);
      expect(events.last['timeLimitSeconds'],1800);
    }
  });


  test('RC19 one global budget across more than 100 sequential requests; persists accepted pages', () async {
    final catalog = List.generate(215, (i) => BookChapter(id: 'c$i', title: '章$i', sort: i+1, contentMd5: hash));
    final long = book.copyWith(catalog: catalog);
    final text = {for (final c in catalog) c.id: '原创正文'};
    var debits = 0, network = 0, saved = 0;
    final events = <Map<String,Object?>>[];
    final collector = QimaoReviewCollector(minimumInterval: Duration.zero, onMetrics: events.add,
      bookPage: (_,_,_) async => throw StateError('not requested'),
      bubbles: (_,chapter,_) async {
        expect(debits, ++network);
        return {'data': {'chapters': [{'chapter_id': chapter, 'bubbles': [{'p':pid('原创正文'),'c':1}]}]}};
      }, paragraphPage: (_,chapter,_,_,_) async {
        expect(debits, ++network);
        return {'data': {'time_zone': {'comment_list': [{'comment_id':'r-$chapter','content':'原创评论'}]}}};
      });
    final result = await collector.collect(long,text,DownloadEpubOptions(bookReviews:false,
      authorizedOnlineReviews:true,paragraphReviewLimit:1,collectionPlan:ParagraphCollectionPlan()),null,
      taskRequestLimit:500,beforeNetwork:() async { debits++; },
      persistRows:(rows) async { saved += rows.length; });
    expect(network,430); expect(debits,network); expect(saved,215);
    expect(result.paragraphComplete,isTrue); expect(events.last['requests'],430);
  });

  test('RC16 independent scan does not request book or paragraph detail', () async {
    final events=<Map<String,Object?>>[];
    var calls=0;
    final collector=QimaoReviewCollector(maxRequests:2,minimumInterval:Duration.zero,
      onMetrics:events.add,bookPage:(_,_,_) async => throw StateError('not expected'),
      bubbles:(_,_,_) async {calls++;return bubbleResponse([{'p':pid('另一段'),'c':3}]);},
      paragraphPage:(_,_,_,_,_) async => throw StateError('not expected'));
    final result=await collector.collect(book,chapters,DownloadEpubOptions(
      bookReviews:false,authorizedOnlineReviews:true,collectionPlan:ParagraphCollectionPlan(scanOnly:true)),null);
    expect(calls,1);
    expect(events.last['requests'],1);
    expect(events.last['paragraphRequests'],0);
    expect(events.last['paragraphCoverageV1'],'P');
    expect(result.reviews,isEmpty);
    expect(result.paragraphComplete,isFalse);
  });

  test('RC16 preserved stable IDs satisfy a scope or seed its deficit', () async {
    final anchor=ReviewAnchor.capture(chapters['c1']!.split('\n'),1);
    final old=Review(type:ReviewType.paragraph,source:'qimao-response',bookId:'123',
      chapterId:'c1',id:'p1',body:'旧评论',anchor:anchor);
    final events=<Map<String,Object?>>[];
    var details=0,books=0;
    final collector=QimaoReviewCollector(maxRequests:10,minimumInterval:Duration.zero,
      onMetrics:events.add,bookPage:(_,_,_) async {books++;return bookPage(null);},
      bubbles:(_,_,_) async => bubbleResponse([{'p':pid('另一段'),'c':2}]),
      paragraphPage:(_,_,_,cursor,_) async {details++;return paragraphPage(cursor);});
    DownloadEpubOptions setting(int limit)=>DownloadEpubOptions(authorizedOnlineReviews:true,
      bookReviews:false,paragraphReviewLimit:limit,
      collectionPlan:ParagraphCollectionPlan(preserved:[old,old]));
    final first=await collector.collect(book,chapters,setting(1),null);
    expect(details,0);
    expect(first.paragraphComplete,isTrue);
    expect(events.last['rc16SatisfiedScopes'],1);
    final second=await collector.collect(book,chapters,setting(2),null);
    expect(second.reviews.map((r)=>r.id),['p2']);
    expect(second.paragraphComplete,isTrue);
    expect(details,2);
    expect(books,0);
  });

  test('RC16 strategy and budget retain hard boundaries', () {
    final prior=ParagraphCoverage.parse('CPUUUE')!;
    final plan=ParagraphCollectionPlan(prior:prior);
    expect(plan.chapterOrder(6),[2,3,4,1,0,5]);
    expect(plan.bubbleBudget(99,6),50);
    final complete=ParagraphCollectionPlan(prior:prior,strategy:ParagraphCollectionStrategy.complete);
    expect(complete.chapterOrder(6).first,1);
    expect(ParagraphCollectionPlan(scanOnly:true).bubbleBudget(99,6),99);
    expect(plan.gap(3,5,1),2);
    final withScan=ParagraphCollectionPlan(prior:ParagraphCoverage.parse('CUUU'),
      scanned:ParagraphCoverage.parse('NPNP'),strategy:ParagraphCollectionStrategy.complete);
    expect(withScan.planningCoverage(4)?.states,'CPNP');
    expect(withScan.suggestedRange(4),(2,2));
  });

  test('RC16 CRLF exact canonical line accepted, ambiguous duplicate rejected', () {
    final mapping=BubbleMapping.parse('c1','甲\r\n乙\r\n甲\r\n',bubbleResponse([
      {'p':pid('乙'),'c':1},{'p':pid('甲'),'c':2},
    ]));
    expect(mapping.matches.single.anchor.index,1);
    expect(mapping.unresolvedReasons[pid('甲')],'原文重复或哈希冲突');
  });


  test('coverage report distinguishes unknown, failed, ambiguous, empty and target-met chapters', () {
    final report = ParagraphCoverage.parse('NCPPUUEA', expectedChapters: 8)!;
    expect(report.count('N'), 1);
    expect(report.count('U'), 2);
    expect(report.suggestedRange(max: 3), (3, 5));
    expect(report.ranges.length, 6);
    expect(report.complete, isFalse);
    expect(ParagraphCoverage.parse('NC')!.complete, isTrue);
    expect(ParagraphCoverage.parse('EA')!.suggestedRange(), isNull);
    expect(ParagraphCoverage.parse('N?', expectedChapters: 2), isNull);
    expect(ParagraphCoverage.parse('NC', expectedChapters: 3), isNull);
  });

  test('scarce budget reserves a request for the next chapter and reports incomplete scope', () async {
    final many = book.copyWith(catalog: [
      BookChapter(id: 'c1', title: '第一章', sort: 1, contentMd5: hash),
      BookChapter(id: 'c2', title: '第二章', sort: 2, contentMd5: hash),
    ]);
    final events = <Map<String, Object?>>[];
    final calls = <String>[];
    final collector = QimaoReviewCollector(maxRequests: 5, minimumInterval: Duration.zero,
      onMetrics: events.add,
      bookPage: (_, _, _) async => {'data': {'list': [{'comment_id': 'b', 'content': '原创书评'}],
        'evaluates_info': {'eval_comment_count': 1}}},
      bubbles: (_, chapter, _) async => {'data': {'chapters': [{'chapter_id': chapter,
        'bubbles': [{'p': pid('原创正文'), 'c': chapter == 'c1' ? 2 : 1}]}]}},
      paragraphPage: (_, chapter, _, cursor, _) async {
        calls.add(chapter);
        return {'data': {'comment_list': [{'comment_id': '$chapter-1', 'content': '原创评论'}],
          if (chapter == 'c1') 'next_id': 'more'}};
      });
    final result = await collector.collect(many, {'c1': '原创正文', 'c2': '原创正文'},
      const DownloadEpubOptions(authorizedOnlineReviews: true, bookReviewLimit: 1, paragraphReviewLimit: 2), null);
    expect(calls, ['c1', 'c2']);
    expect(result.paragraphComplete, isFalse);
    expect(events.last['paragraphCoverageV1'], 'PC');
    expect(events.last['matchedSourceRows'], 3);
    expect(events.last['matchedTargetRows'], 3);
    expect(events.last['matchedCollectedRows'], 2);
  });

  test('within one chapter prioritize the paragraph with more obtainable reviews', () async {
    final calls = <String>[];
    final collector = QimaoReviewCollector(maxRequests: 3, minimumInterval: Duration.zero,
      bookPage: (_, _, _) async => {'data': {'list': [{'comment_id': 'b', 'content': '原创书评'}],
        'evaluates_info': {'eval_comment_count': 1}}},
      bubbles: (_, _, _) async => bubbleResponse([
        {'p': pid(' 原创正文 '), 'c': 1}, {'p': pid('另一段'), 'c': 9},
      ]),
      paragraphPage: (_, _, id, _, _) async {
        calls.add(id);
        return {'data': {'comment_list': [
          for (var i = 0; i < 5; i++) {'comment_id': 'p$i', 'content': '原创评论$i'},
        ]}};
      });
    final result = await collector.collect(book, chapters, const DownloadEpubOptions(
      authorizedOnlineReviews: true, bookReviewLimit: 1, paragraphReviewLimit: 5, allowWithoutReviews: true), null);
    expect(calls, [pid('另一段')]);
    expect(result.reviews.where((r) => r.chapterId != null).length, 5);
    expect(result.paragraphSourceCounts.values, containsAll([1, 9]));
    expect(result.paragraphComplete, isFalse);
  });
  test('chapter scan reserves detail budget and round robins instead of exhausting first chapter', () async {
    await ReviewCheckpoint.clearAll();
    addTearDown(ReviewCheckpoint.clearAll);
    final many = book.copyWith(catalog: [for (var i = 1; i <= 6; i++)
      BookChapter(id: 'c$i', title: '原创章节$i', sort: i, contentMd5: hash)]);
    final texts = {for (final ch in many.catalog) ch.id: '第一段\n第二段\n第三段'};
    final calls = <String>[];
    final events = <Map<String, Object?>>[];
    QimaoReviewCollector make() => QimaoReviewCollector(useCheckpoints: true, maxRequests: 7,
      minimumInterval: Duration.zero, onMetrics: events.add,
      bookPage: (_, _, _) async => {'data': {'list': [{'comment_id': 'b', 'content': '原创书评'}],
        'evaluates_info': {'eval_comment_count': 1}}},
      bubbles: (_, id, _) async {
        calls.add('bubble:$id');
        return {'data': {'chapters': [{'chapter_id': id, 'bubbles': [
          for (final line in texts[id]!.split('\n')) {'p': pid(line), 'c': 1}
        ]}]}};
      },
      paragraphPage: (_, id, paragraph, _, _) async {
        calls.add('paragraph:$id');
        return {'data': {'comment_list': [{'comment_id': '$id-$paragraph', 'content': '原创段评'}]}};
      });
    const setting = DownloadEpubOptions(authorizedOnlineReviews: true, bookReviewLimit: 1,
      paragraphReviewLimit: 1);
    final first = await make().collect(many, texts, setting, null);
    expect(calls, ['bubble:c1', 'bubble:c2', 'bubble:c3', 'paragraph:c1', 'paragraph:c2', 'paragraph:c3']);
    expect(events.last['checkedChapters'], 3);
    expect(events.last['coveredChapters'], 3);
    expect(first.paragraphComplete, isFalse);
    calls.clear();
    final second = await make().collect(many, texts, setting, null);
    expect(events.last['checkedChapters'], 6);
    expect(second.reviews.where((r) => r.chapterId != null).length, greaterThan(3));
    expect(second.reviews.where((r) => r.chapterId == 'c1'), isNotEmpty);
    expect(events.last['requests'], lessThanOrEqualTo(7));
    expect(calls.where((v) => v == 'bubble:c1'), isEmpty);
  });

  test('budget stops network but next explicit run reuses verified pages', () async {
    await ReviewCheckpoint.clearAll();
    addTearDown(ReviewCheckpoint.clearAll);
    final calls = <String>[];
    QimaoReviewCollector make() => QimaoReviewCollector(useCheckpoints: true,
      maxRequests: 3, minimumInterval: Duration.zero,
      bookPage: (_, cursor, _) async { calls.add('book:$cursor'); return bookPage(cursor); },
      bubbles: (_, _, _) async { calls.add('bubble'); return bubbleResponse([{'p': pid(' 原创正文 '), 'c': 2}]); },
      paragraphPage: (_, _, _, cursor, _) async { calls.add('paragraph:$cursor'); return paragraphPage(cursor); });
    final first = await make().collect(book, chapters, options, null);
    expect(calls, ['book:null', 'book:cursor-1', 'bubble']);
    expect(first.reviews.length, 2);
    expect(first.paragraphComplete, isFalse);
    calls.clear();
    final second = await make().collect(book, chapters, options, null);
    expect(calls, ['paragraph:null', 'paragraph:p-next']);
    expect(second.reviews.length, 4);
    expect(second.paragraphComplete, isTrue);
    calls.clear();
    await make().collect(book, {...chapters, 'c1': 'changed'}, options, null);
    expect(calls, ['bubble']);
  });

  test('append-only catalog update reuses old chapters and queries only new chapter', () async {
    await ReviewCheckpoint.clearAll();
    addTearDown(ReviewCheckpoint.clearAll);
    final calls = <String>[];
    QimaoReviewCollector make() => QimaoReviewCollector(useCheckpoints: true,
      minimumInterval: Duration.zero,
      bookPage: (_, cursor, _) async { calls.add('book:$cursor'); return bookPage(cursor); },
      bubbles: (_, id, _) async {
        calls.add('bubble:$id');
        return {'data': {'chapters': [{'chapter_id': id, 'bubbles': [
          {'p': pid(id == 'c1' ? ' 原创正文 ' : '新增正文'), 'c': 2}
        ]}]}};
      },
      paragraphPage: (_, id, _, cursor, _) async {
        calls.add('paragraph:$id:$cursor');
        return paragraphPage(cursor);
      });
    await make().collect(book, chapters, options, null);
    calls.clear();
    final appended = book.copyWith(catalog: [...book.catalog,
      BookChapter(id: 'c2', title: '新章', sort: 2, contentMd5: hash)]);
    final next = await make().collect(appended, {...chapters, 'c2': '新增正文'}, options, null);
    expect(calls, ['bubble:c2', 'paragraph:c2:null', 'paragraph:c2:p-next']);
    expect(next.reviews.where((r) => r.chapterId == 'c1').length, 2);
    expect(next.reviews.where((r) => r.chapterId == 'c2').length, 2);
    expect(next.paragraphComplete, isTrue);
  });

  test('terminal partial pages and empty paragraphs are reused without claiming completeness', () async {
    await ReviewCheckpoint.clearAll();
    addTearDown(ReviewCheckpoint.clearAll);
    final calls = <String>[];
    final events = <Map<String, Object?>>[];
    QimaoReviewCollector make() => QimaoReviewCollector(useCheckpoints: true,
      minimumInterval: Duration.zero, onMetrics: events.add,
      bookPage: (_, cursor, _) async {
        calls.add('book:$cursor');
        return {'data': {'evaluates_info': {'score': '9.5', 'eval_people_count': 100, 'eval_comment_count': 100},
          'list': [{'comment_id': 'b1', 'content': '原创首批书评'}]}};
      },
      bubbles: (_, _, _) async {
        calls.add('bubble');
        return bubbleResponse([{'p': pid(' 原创正文 '), 'c': 2}]);
      },
      paragraphPage: (_, _, _, cursor, _) async {
        calls.add('paragraph:$cursor');
        return {'data': {'time_zone': {'comment_list': []}}};
      });
    final first = await make().collect(book, chapters, options, null);
    expect(calls, ['book:null', 'bubble', 'paragraph:null']);
    expect(first.bookComplete, isFalse);
    expect(first.paragraphComplete, isFalse);
    expect(first.reviews.length, 1);
    calls.clear();
    final second = await make().collect(book, chapters, options, null);
    expect(calls, isEmpty);
    expect(second.bookComplete, isFalse);
    expect(second.paragraphComplete, isFalse);
    expect(events.last['reusedPages'], 3);
    expect(events.last['bookStopReason'], '来源未提供更多书评游标');
  });

  test('cooperative pause preserves first response, explicit resume uses its cursor', () async {
    await ReviewCheckpoint.clearAll();
    addTearDown(ReviewCheckpoint.clearAll);
    final calls = <String>[];
    late QimaoReviewCollector first;
    first = QimaoReviewCollector(useCheckpoints: true, minimumInterval: Duration.zero,
      bookPage: (_, cursor, _) async {
        calls.add('book:$cursor');
        first.pause();
        return bookPage(cursor);
      },
      bubbles: (_, _, _) async => throw StateError('unexpected'),
      paragraphPage: (_, _, _, _, _) async => throw StateError('unexpected'));
    final partial = await first.collect(book, chapters, options, null);
    expect(calls, ['book:null']);
    expect(partial.reviews.single.body, '原创书评一');
    expect(partial.sourceWarnings.any((v) => v.contains('暂停')), isTrue);
    expect(first.isActive, isFalse);
    calls.clear();
    final second = QimaoReviewCollector(useCheckpoints: true, minimumInterval: Duration.zero,
      bookPage: (_, cursor, _) async { calls.add('book:$cursor'); return bookPage(cursor); },
      bubbles: (_, _, _) async => bubbleResponse([]),
      paragraphPage: (_, _, _, _, _) async => throw StateError('unexpected'));
    final resumed = await second.collect(book, chapters, options, null);
    expect(calls, ['book:cursor-1']);
    expect(resumed.bookComplete, isTrue);
  });

  test('invalid cursor without reported total cannot mark incomplete book reviews complete', () async {
    final collector = QimaoReviewCollector(minimumInterval: Duration.zero,
      bookPage: (_, _, _) async => {'data': {'list': [{'content': '原创'}], 'next_id': []}},
      bubbles: (_, _, _) async => throw StateError('unexpected'),
      paragraphPage: (_, _, _, _, _) async => throw StateError('unexpected'));
    final result = await collector.collect(book, chapters, const DownloadEpubOptions(
      authorizedOnlineReviews: true, paragraphReviews: false, bookReviewLimit: 20), null);
    expect(result.reviews.length, 1);
    expect(result.bookComplete, isFalse);
  });
  test('task metrics report actual checked chapters, requests and acquired rows', () async {
    final events = <Map<String, Object?>>[];
    final collector = QimaoReviewCollector(minimumInterval: Duration.zero,
      onMetrics: events.add,
      bookPage: (_, cursor, _) async => bookPage(cursor),
      bubbles: (_, _, _) async => bubbleResponse([{'p': pid(' 原创正文 '), 'c': 2}]),
      paragraphPage: (_, _, _, cursor, _) async => paragraphPage(cursor));
    final result = await collector.collect(book, chapters, options, null);
    expect(events.first['checkedChapters'], 0);
    expect(events.last['reviewPhase'], 'finished');
    expect(events.last['requests'], 5);
    expect(events.last['checkedChapters'], 1);
    expect(events.last['bookCollected'], 2);
    expect(events.last['paragraphCollected'], 2);
    expect(result.reviews.length, 4);
  });
  test('malformed bubble rows and conflicting counts do not discard valid neighbors', () {
    final result = BubbleMapping.parse('c1', chapters['c1']!, bubbleResponse([
      {'p': pid(' 原创正文 '), 'c': 2},
      {'p': 'invalid', 'c': 3},
      {'p': pid('另一段'), 'c': 1},
      {'p': pid('另一段'), 'c': 3},
    ]));
    expect(result.matches.single.anchor.index, 0);
    expect(result.malformedRows, 2);
  });

  test('raw whitespace and duplicate paragraph IDs do not guess a match', () {
    final result = BubbleMapping.parse('c1', chapters['c1']!, bubbleResponse([
      {'p': pid(' 原创正文 '), 'c': 2},
      {'p': pid('原创正文'), 'c': 1},
      {'p': pid('重复'), 'c': 1},
    ]));
    expect(result.matches.single.anchor.index, 0);
    expect(result.unresolved, [pid('原创正文'), pid('重复')]);
    expect(BookChapter.fromJson({'id': 'c1', 'content_md5': hash}).contentMd5, hash);
    expect(BookChapter.fromJson({'id': 'c1', 'content_md5': 'invalid'}).contentMd5, isNull);
  });

  test('automatic task paginates, deduplicates, limits and embeds actual reviews and ratings', () async {
    final calls = <String>[];
    final collector = QimaoReviewCollector(minimumInterval: Duration.zero,
      bookPage: (id, cursor, sort) async {
        calls.add('book:$cursor'); return bookPage(cursor);
      },
      bubbles: (id, chapter, contentMd5) async {
        expect(contentMd5, hash);
        calls.add('bubble'); return bubbleResponse([{'p': pid(' 原创正文 '), 'c': 2}]);
      },
      paragraphPage: (id, chapter, paragraph, cursor, sort) async {
        expect(paragraph, pid(' 原创正文 '));
        calls.add('paragraph:$cursor'); return paragraphPage(cursor);
      });
    final progress = <String>[];
    final output = await prepareDownloadEpub(book, chapters, options: options,
      contextSource: collector.collect, onStatus: progress.add);
    expect(output.warnings, isEmpty);
    expect(output.bookReviewCount, 2);
    expect(output.paragraphReviewCount, 2);
    final zip = ZipDecoder().decodeBytes(output.bytes, verify: true);
    String read(String path) => utf8.decode(zip.findFile(path)!.content);
    expect(read('EPUB/info.xhtml'), contains('1.3万人评价'));
    expect(read('EPUB/info.xhtml'), contains('9.5'));
    expect(read('EPUB/reviews.xhtml'), contains('原创书评二'));
    expect(read('EPUB/reviews.xhtml'), contains('review-meta'));
    expect(read('EPUB/reviews.xhtml'), contains('点赞：9'));
    expect(read('EPUB/reviews.xhtml'), isNot(contains('<h3>评论 ')));
    expect(read('EPUB/text/chapter-1.xhtml'), contains('原创段评二'));
    expect(progress.any((s) => s.contains('段评')), isTrue);
    expect(calls, ['book:null', 'book:cursor-1', 'bubble', 'paragraph:null', 'paragraph:p-next']);
    await collector.collect(book, chapters, options, null);
    expect(calls.length, 5);
    await collector.collect(book, {...chapters, 'c1': 'changed'}, options, null);
    expect(calls.length, greaterThan(5));
  });

  test('authorization never persists; rating-only mode uses one page and no paragraph requests', () async {
    var calls = 0;
    final collector = QimaoReviewCollector(minimumInterval: Duration.zero,
      bookPage: (_, _, _) async { calls++; return bookPage(null); },
      bubbles: (_, _, _) async => throw StateError('unexpected'),
      paragraphPage: (_, _, _, _, _) async => throw StateError('unexpected'));
    expect(DownloadEpubOptions.fromJson(options.toJson()).authorizedOnlineReviews, isFalse);
    await collector.collect(book, chapters, const DownloadEpubOptions(), null);
    expect(calls, 0);
    final result = await prepareDownloadEpub(book, chapters,
      options: const DownloadEpubOptions(bookReviews: false, paragraphReviews: false, authorizedOnlineReviews: true),
      contextSource: collector.collect);
    expect(calls, 1);
    expect(result.bookReviewCount, 0);
    final zip = ZipDecoder().decodeBytes(result.bytes);
    expect(utf8.decode(zip.findFile('EPUB/info.xhtml')!.content), contains('9.5'));
  });

  test('known folded parameter error preserves ratings and lets paragraph collection start', () async {
    var calls = 0;
    final collector = QimaoReviewCollector(minimumInterval: Duration.zero,
      bookPage: (_, cursor, _) async {
        if (cursor == null) {
          return {'data': {
          'evaluates_info': {'score': '9.5', 'eval_people_count': 10, 'eval_comment_count': 10},
          'list': [{'comment_id': 'b1', 'content': '原创书评'}],
          'fold_data': {'is_have': '1'},
          }};
        }
        if (cursor == QimaoBookPaging.folded(null)) {
          return {'data': {
          'comment_list': [{'comment_id': 'vote1', 'content': '', 'eval_rating': 1}],
          'next_id': 'next',
          }, '_qimao_book_source': 'folded'};
        }
        throw const FoldedReviewParameterException();
      },
      bubbles: (_, _, _) async { calls++; return bubbleResponse([{'p': pid(' 原创正文 '), 'c': 2}]); },
      paragraphPage: (_, _, _, cursor, _) async => paragraphPage(cursor));
    final result = await collector.collect(book, chapters, const DownloadEpubOptions(
      authorizedOnlineReviews: true, bookReviewLimit: 20, paragraphReviewLimit: 2, allowWithoutReviews: true), null);
    expect(calls, 1);
    expect(result.reviews.where((r) => r.isRatingOnly).length, 1);
    expect(result.reviews.where((r) => r.chapterId != null).length, 2);
    expect(result.bookComplete, isFalse);
    expect(result.paragraphComplete, isTrue);
  });

  test('permission failure stops subsequent calls and preserves prior pages', () async {
    var calls = 0;
    final collector = QimaoReviewCollector(minimumInterval: Duration.zero,
      bookPage: (_, cursor, _) async {
        calls++;
        if (cursor != null) throw StateError('denied');
        return bookPage(null);
      },
      bubbles: (_, _, _) async { calls++; throw StateError('unexpected'); },
      paragraphPage: (_, _, _, _, _) async { calls++; throw StateError('unexpected'); });
    final result = await collector.collect(book, chapters, options, null);
    expect(calls, 2);
    expect(result.reviews.single.body, '原创书评一');
    expect(result.bookComplete, isFalse);
    expect(result.paragraphComplete, isFalse);
    expect(result.sourceWarnings, isNotEmpty);
    expect(() => buildDownloadEpub(book, chapters, options: const DownloadEpubOptions(), reviews: result), throwsStateError);
  });

  test('repeated cursor and premature empty page remain incomplete', () async {
    final collector = QimaoReviewCollector(minimumInterval: Duration.zero,
      bookPage: (_, cursor, _) async => bookPage(cursor, repeated: true),
      bubbles: (_, _, _) async => throw StateError('unexpected'),
      paragraphPage: (_, _, _, _, _) async => throw StateError('unexpected'));
    final result = await collector.collect(book, chapters, const DownloadEpubOptions(
      authorizedOnlineReviews: true, bookReviewLimit: 3, paragraphReviews: false), null);
    expect(result.bookComplete, isFalse);
    expect(result.reviews.length, 2);
    expect(result.sourceWarnings, isNotEmpty);
  });

  test('request budget never marks unchecked chapters as complete', () async {
    var calls = 0;
    final collector = QimaoReviewCollector(minimumInterval: Duration.zero, maxRequests: 1,
      bookPage: (_, _, _) async { calls++; return bookPage(null); },
      bubbles: (_, _, _) async { calls++; return bubbleResponse([]); },
      paragraphPage: (_, _, _, _, _) async => throw StateError('unexpected'));
    final result = await collector.collect(book, chapters, options, null);
    expect(calls, 1);
    expect(result.bookComplete, isFalse);
    expect(result.paragraphComplete, isFalse);
  });
}
