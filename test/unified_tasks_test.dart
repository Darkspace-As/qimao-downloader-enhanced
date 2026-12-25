import 'dart:async';
import 'package:swiftcat_downloader/core/api_client.dart';
import 'package:swiftcat_downloader/enhanced/download/qimao_review_data.dart';
import 'package:swiftcat_downloader/providers/book_provider.dart';
import 'dart:io';
import 'package:swiftcat_downloader/models/book.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:swiftcat_downloader/enhanced/download/download_epub.dart';
import 'package:swiftcat_downloader/enhanced/download/download_history.dart';
import 'package:swiftcat_downloader/enhanced/download/download_settings.dart';
import 'package:swiftcat_downloader/enhanced/download/fanqie_chapter_cache.dart';
import 'package:swiftcat_downloader/enhanced/download/fanqie_service_client.dart';
import 'package:swiftcat_downloader/enhanced/download/epub_review_recovery.dart';
import 'package:swiftcat_downloader/enhanced/reviews/review.dart';
import 'package:swiftcat_downloader/providers/reader_tasks.dart';

class _BookOnlyApi extends ApiClient {
  _BookOnlyApi(this.book);
  final Book book;
  @override
  Future<Book> fetchBookInfo(String bookId) async => book.copyWith(catalog: []);
  @override
  Future<List<BookChapter>> fetchChapterList(String bookId) async =>
      fail('Independent book reviews do not need chapters');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late FanqieServiceClient client;
  late List<String> seen;
  late int stopAt;
  const channel = MethodChannel('plugins.flutter.io/path_provider');
  setUp(() async {
    root = await Directory.systemTemp.createTemp('maofan-queue-');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async => root.path);
    seen = [];
    stopAt = -1;
    client = FanqieServiceClient(
      (path, q) async {
        switch (path) {
          case '/api/detail':
            return {
              'book_id': '123',
              'book_name': '山月',
              'author': '测试',
              'chapter_total': 121,
              'category': '文学',
              'score': '9.4',
              'score_count': '76',
            };
          case '/api/book':
            final start = int.parse(q['offset']!);
            final end = start == 0 ? 80 : 121;
            return {
              'book_id': '123',
              'total': 121,
              'chapters': [
                for (var i = start + 1; i <= end; i++)
                  {'item_id': '$i', 'title': '第$i章'},
              ],
              'has_more': end != 121,
              'next_offset': end,
            };
          case '/api/chapter':
            final id = q['item_id']!;
            if (seen.length == stopAt) throw const SocketException('offline');
            seen.add(id);
            return {
              'book_id': '123',
              'item_id': id,
              'completeness': 'website_visible_content',
              'content': '正文第$id段',
            };
          case '/api/comment':
            return {
              'book_id': '123',
              'scope': 'book_reviews',
              'has_more': false,
              'total': 2,
              'comments': [
                {'comment_id': 'a', 'score': 2},
                {'comment_id': 'b', 'text': '读后感'},
              ],
            };
          default:
            throw StateError(path);
        }
      },
      interval: Duration.zero,
      paragraphSource: (book, chapters) async => DownloadReviewData(
        paragraphComplete: true,
        reviews: [
          Review(
            type: ReviewType.paragraph,
            source: 'fanqie',
            bookId: book.bookId,
            chapterId: '121',
            id: 'p',
            body: '段落感想',
            anchor: ReviewAnchor(index: 0, text: '正文第121段'),
          ),
        ],
      ),
    );
  });
  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    await root.delete(recursive: true);
  });
  test(
    'restart finishes only a verified, scoped chapter rename once',
    () async {
      final book = await client.detail('123');
      final chapter = book.catalog.first;
      final cache = await FanqieChapterCache.open(root, 'pending', book);
      await cache.save(chapter, '已核验正文');
      final finalFile = (await cache.dir.list().single) as File;
      final pending = await finalFile.rename('${finalFile.path}.tmp');
      final bytes = await pending.readAsBytes();
      final reopened = await FanqieChapterCache.open(root, 'pending', book);
      expect(await reopened.read(chapter), '已核验正文');
      expect(await pending.exists(), isFalse);
      expect(await reopened.read(chapter), '已核验正文');
      await cache.save(chapter, '较新正文');
      await pending.writeAsBytes(bytes);
      expect(await reopened.read(chapter), '较新正文');
      await finalFile.delete();
      await pending.writeAsBytes(bytes.sublist(0, bytes.length - 1));
      expect(await reopened.read(chapter), isNull);
      expect(await finalFile.exists(), isFalse);
      await pending.writeAsBytes(bytes);
      await cache.save(book.catalog[1], '其他章节');
      final other = await cache.dir
          .list()
          .where((e) => !e.path.endsWith('.tmp'))
          .single;
      await other.rename('${other.path}.tmp');
      await File('${other.path}.tmp').writeAsBytes(bytes);
      expect(await reopened.read(book.catalog[1]), isNull);
      expect(await reopened.read(chapter), '已核验正文');
    },
  );

  test(
    '121 chapters resume after 63, refetch only damaged cache, retain ratings and last footnote',
    () async {
      final book = await client.detail('123');
      expect(book.scoreText, '9.4');
      expect(book.catalog.length, 121);
      final cache = await FanqieChapterCache.open(root, 't', book);
      await expectLater(
        client.download(
          book,
          1,
          121,
          reviewLimit: 2,
          checkpoint: cache.save,
          cancelled: () => seen.length >= 63,
        ),
        throwsA(isA<FanqiePaused>()),
      );
      expect(seen.length, 63);
      final file = (await cache.dir.list().first) as File;
      await file.writeAsBytes([1, 2, 3]);
      final again = await FanqieChapterCache.open(root, 't', book);
      final bundle = await client.download(
        book,
        1,
        121,
        reviewLimit: 2,
        checkpoint: again.save,
        restore: again.read,
        includeParagraphs: true,
      );
      expect(seen.length, 122);
      expect(seen.toSet().length, 121);
      expect(seen.last, '121');
      final out = bundle.exportEpub(
        const DownloadEpubOptions(bookReviews: true, paragraphReviews: true),
        1,
        121,
      );
      expect(out.bookReviewCount, 2);
      expect(out.paragraphReviewCount, 1);
      final recovered = EpubReviewRecovery.read(out.bytes, bundle.book);
      expect(recovered.rows.singleWhere((row) => row.isRatingOnly).id, 'a');
      expect(
        recovered.rows
            .singleWhere((row) => row.type == ReviewType.paragraph)
            .chapterId,
        '121',
      );
      expect(recovered.rows.map((row) => row.id), containsAll(['a', 'b', 'p']));
      const samples = String.fromEnvironment('MAOFAN_SAMPLE_DIR');
      if (samples.isNotEmpty) {
        final dir = await Directory(samples).create(recursive: true);
        await File(
          '${dir.path}/sample-resume-121.epub',
        ).writeAsBytes(out.bytes, flush: true);
      }
      await FanqieChapterCache.remove(root, 't');
      expect(cache.dir.existsSync(), false);
    },
  );
  test(
    'revocation clears preview caches and a late response cannot survive reauthorization',
    () async {
      final started = Completer<void>();
      final release = Completer<void>();
      final provider = ProviderContainer(
        overrides: [
          fanqieContentProvider.overrideWithValue(
            FanqieServiceClient((path, params) async {
              expect(path, '/api/comment');
              started.complete();
              await release.future;
              return {
                'book_id': '123',
                'scope': 'book_reviews',
                'has_more': false,
                'total': 1,
                'comments': [
                  {'comment_id': 'late', 'text': '已过期的响应'},
                ],
              };
            }, interval: Duration.zero),
          ),
        ],
      );
      addTearDown(provider.dispose);
      final change = provider.read(setReviewAccessProvider);
      await change(true);
      final book = await client.detail('123');
      final row = Review(type: ReviewType.book, id: 'a', rating: 2);
      final page = QimaoBookReviews(const BookEvaluation(commentCount: 1), [
        row,
      ]);
      provider.read(qimaoReviewSessionsProvider.notifier).state = {
        '123': QimaoReviewSession(bookReviews: page),
      };
      provider.read(verifiedPreviewProvider.notifier).state = {
        '123': (DateTime.now(), ReviewSort.hot, page),
      };
      provider.read(fanqieRecentProvider.notifier).state = {
        '123': [row],
      };
      provider.read(autoReviewStatusProvider.notifier).state = {'123': '已加载'};
      provider.read(qimaoEvaluationCacheProvider.notifier).state = {
        '123': {'评分': '9'},
      };
      provider.read(qimaoTaskReviewsProvider.notifier).state = {
        '123': DownloadReviewData(reviews: [row]),
      };
      await provider
          .read(readerTasksProvider.notifier)
          .enqueue(ReaderSite.fanqie, book, ReaderAction.bookReviews);
      await started.future.timeout(const Duration(seconds: 5));
      final job = provider.read(readerTasksProvider).single;
      await change(false);
      expect(await provider.read(reviewConsentProvider.future), isFalse);
      expect(provider.read(qimaoReviewSessionsProvider), isEmpty);
      expect(provider.read(verifiedPreviewProvider), isEmpty);
      expect(provider.read(qimaoTaskReviewsProvider), isEmpty);
      expect(provider.read(qimaoEvaluationCacheProvider), isEmpty);
      expect(provider.read(autoReviewStatusProvider), isEmpty);
      expect(provider.read(fanqieRecentProvider), isEmpty);
      await change(true);
      expect(await provider.read(reviewConsentProvider.future), isTrue);
      release.complete();
      for (
        var n = 0;
        n < 500 && provider.read(readerTasksProvider).isNotEmpty;
        n++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(provider.read(readerTasksProvider), isEmpty);
      expect((await DownloadHistory.readRecord(job.id))['status'], '失败');
      expect(await DownloadHistory.existingPath(job.id), isNull);
      expect(provider.read(fanqieRecentProvider), isEmpty);
    },
  );

  test(
    'Qimao one tap reuses only verified source order, even with a lower quota',
    () async {
      await DownloadSettings.saveReviewConsent(true);
      const options = DownloadEpubOptions(
        bookReviews: true,
        bookReviewLimit: 1,
      );
      await DownloadSettings.save(options);
      final book = await client.detail('123');
      final (page, warning) = await QimaoReviewImport.loadBookPreview(
        '123',
        2,
        (_) async => {
          'data': {
            'evaluates_info': {'eval_comment_count': 3},
            'list': [
              {'comment_id': 'first', 'content': '', 'eval_rating': 2},
              {'comment_id': 'next', 'content': '推荐'},
              {'comment_id': 'extra', 'content': '超额'},
            ],
          },
        },
      );
      expect(warning, isNull);
      expect(page.reviews.first.id, 'next');
      expect(page.inSourceOrder.first.id, 'first');
      final now = DateTime.now();
      final entry = (now, ReviewSort.hot, page);
      expect(reusableBookPreview(entry, 'other', options), isNull);
      expect(
        reusableBookPreview((now, ReviewSort.newest, page), '123', options),
        isNull,
      );
      expect(
        reusableBookPreview(
          (now.subtract(const Duration(minutes: 10)), ReviewSort.hot, page),
          '123',
          options,
        ),
        isNull,
      );
      expect(
        reusableBookPreview(
          entry,
          '123',
          const DownloadEpubOptions(bookReviews: true, bookReviewLimit: 3),
        ),
        isNull,
      );
      final c = ProviderContainer();
      addTearDown(c.dispose);
      c.read(verifiedPreviewProvider.notifier).state = {'123': entry};
      await c
          .read(readerTasksProvider.notifier)
          .enqueue(ReaderSite.qimao, book, ReaderAction.bookReviews);
      for (var n = 0; n < 500 && c.read(readerTasksProvider).isNotEmpty; n++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(c.read(readerTasksProvider), isEmpty);
      final record = (await DownloadHistory.list()).single;
      expect(record['status'], '完成', reason: record.toString());
      final m = record['metrics'];
      expect(m['bookPreviewReused'], true);
      expect(m['bookReceived'], 3);
      expect(m['bookTarget'], 1);
      expect(m['bookCollected'], 1);
      expect(m['bookReportedTotal'], 3);
      expect(m['bookCompletion'], 'target');
      expect(m['writtenBookRatings'], 1);
      expect(m['writtenBookText'], 0);
      expect(m['bodyChapters'], 0);
      final path = await DownloadHistory.verifiedPath(record['recordId']);
      final result = EpubReviewRecovery.read(
        await File(path!).readAsBytes(),
        book.copyWith(
          catalog: [BookChapter(id: 'summary', title: '作品资料', sort: 1)],
        ),
      );
      expect(result.rows.single.id, 'first');
      expect(result.rows.single.isRatingOnly, true);
      expect(seen, isEmpty);
    },
  );

  test(
    'one tap, persistent retry and separate reviews use real history receipts',
    () async {
      await DownloadSettings.saveReviewConsent(true);
      final book = await client.detail('123');
      ProviderContainer create() => ProviderContainer(
        overrides: [fanqieContentProvider.overrideWithValue(client)],
      );
      Future<void> done(ProviderContainer c) async {
        for (
          var n = 0;
          n < 1000 && c.read(readerTasksProvider).isNotEmpty;
          n++
        ) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        expect(c.read(readerTasksProvider), isEmpty);
      }

      final first = create();
      stopAt = 63;
      await first
          .read(readerTasksProvider.notifier)
          .enqueue(ReaderSite.fanqie, book, ReaderAction.epub);
      await done(first);
      first.dispose();
      final record = (await DownloadHistory.list()).single;
      expect(record['status'], '失败');
      expect(seen.length, 63);
      expect(record['completedChapters'], 63);
      final second = create();
      stopAt = 67;
      await second.read(readerTasksProvider.notifier).retry(record);
      await done(second);
      second.dispose();
      final again = (await DownloadHistory.list()).single;
      expect(again['recordId'], record['recordId']);
      expect(again['status'], '失败');
      expect(again['completedChapters'], 67);
      expect(seen, [for (var i = 1; i <= 67; i++) '$i']);
      stopAt = -1;
      final c = create();
      addTearDown(c.dispose);
      final queue = c.read(readerTasksProvider.notifier);
      await queue.retry(again);
      await queue.enqueue(ReaderSite.fanqie, book, ReaderAction.bookReviews);
      await done(c);
      expect(seen.length, 121);
      await expectLater(queue.retry(record), throwsStateError);
      final records = await DownloadHistory.list();
      expect(records.length, 2);
      for (final row in records) {
        expect(row['status'], anyOf('完成', '部分完成'), reason: row.toString());
        expect(await DownloadHistory.verifiedPath(row['recordId']), isNotNull);
        if (row['taskKind'] == 'bookReviews') {
          expect(row['metrics']['writtenBook'], 2);
          expect(row['metrics']['writtenBookRatings'], 1);
          expect(row['metrics']['writtenBookText'], 1);
          expect(row['metrics']['bookPages'], 1);
          expect(row['metrics']['bookCompletion'], 'source_end');
          expect(row['completedChapters'], 0);
        } else {
          expect(row['completedChapters'], 121);
          expect(row['recordId'], record['recordId']);
        }
      }
    },
  );

  void pauseTest(ReaderSite site, bool offline) {
    test(
      '${site.name} pause during a review request and retry the same receipt (offline=$offline)',
      () async {
        final book = await client.detail('123');
        final started = Completer<void>(), release = Completer<void>();
        var calls = 0;
        Future<Map<String, dynamic>> page() async {
          calls++;
          final first = calls == 1;
          if (first) {
            started.complete();
            await release.future;
            if (offline) throw const SocketException('delayed failure');
          }
          return site == ReaderSite.qimao
              ? {
                  'data': {
                    'evaluates_info': {'eval_comment_count': 2},
                    if (first) 'next_id': '200',
                    'list': [
                      {'comment_id': 'first', 'content': '', 'eval_rating': 2},
                      if (!first) {'comment_id': 'next', 'content': '推荐'},
                    ],
                  },
                }
              : {
                  'book_id': '123',
                  'scope': 'book_reviews',
                  'has_more': first,
                  'total': 2,
                  if (first) 'cursor': 'second',
                  'comments': [
                    {'comment_id': 'first', 'score': 2},
                    if (!first) {'comment_id': 'next', 'text': '推荐'},
                  ],
                };
        }

        final c = ProviderContainer(
          overrides: [
            apiClientProvider.overrideWithValue(_BookOnlyApi(book)),
            qimaoBookPageProvider.overrideWithValue(
              (id, {String? nextId, String tagId = '1', String sort = '1'}) =>
                  page(),
            ),
            fanqieContentProvider.overrideWithValue(
              FanqieServiceClient((path, q) {
                if (path == '/api/book' || path == '/api/chapter') {
                  fail(
                    'Independent book reviews must not request a catalog or chapter',
                  );
                }
                return path == '/api/comment' ? page() : client.read(path, q);
              }, interval: Duration.zero),
            ),
          ],
        );
        addTearDown(c.dispose);
        await c.read(setReviewAccessProvider)(true);
        await DownloadSettings.save(
          const DownloadEpubOptions(bookReviews: true, bookReviewLimit: 2),
        );
        final queue = c.read(readerTasksProvider.notifier);
        Future<void> drain() async {
          for (
            var i = 0;
            i < 500 && c.read(readerTasksProvider).isNotEmpty;
            i++
          ) {
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }
          expect(c.read(readerTasksProvider), isEmpty);
        }

        await queue.enqueue(site, book, ReaderAction.bookReviews);
        await started.future.timeout(const Duration(seconds: 5));
        final job = c.read(readerTasksProvider).single;
        expect(job.canPause, isTrue);
        queue.pause('old');
        expect(job.pause, isFalse);
        queue.pause(job.id);
        release.complete();
        await drain();
        final paused = (await DownloadHistory.list()).single;
        expect(paused['recordId'], job.id);
        expect(paused['status'], '已暂停');
        expect(paused['message'], contains('重新核验书评'));
        expect(paused['outputSha256'], isNull);
        expect(await DownloadHistory.existingPath(job.id), isNull);
        expect(calls, 1);
        expect(c.read(fanqieRecentProvider), isEmpty);
        await queue.retry(paused);
        await drain();
        final record = (await DownloadHistory.list()).single;
        expect(record['recordId'], job.id);
        expect(record['status'], '完成', reason: record.toString());
        expect(record['metrics']['bookCollected'], 2);
        expect(record['metrics']['writtenBookRatings'], 1);
        expect(record['metrics']['writtenBookText'], 1);
        expect(await DownloadHistory.verifiedPath(job.id), isNotNull);
        expect(calls, 2);
        expect(seen, isEmpty);
        if (site == ReaderSite.fanqie) {
          expect(
            c.read(fanqieRecentProvider)['123']!.map((e) => e.id),
            orderedEquals(['first', 'next']),
          );
        }
      },
    );
  }

  for (final site in ReaderSite.values) {
    pauseTest(site, false);
    pauseTest(site, true);
  }
  test(
    'fanqie cancellation on a later page must not become a partial export',
    () async {
      var calls = 0;
      final adapter = FanqieServiceClient((path, q) async {
        calls++;
        return {
          'book_id': '123',
          'scope': 'book_reviews',
          'has_more': true,
          'cursor': 'more',
          'comments': [
            {'comment_id': 'row', 'score': 2},
          ],
        };
      });
      var checks = 0;
      await expectLater(
        adapter.previewBookReviews(
          '123',
          2,
          interval: Duration.zero,
          cancelled: () => ++checks == 3,
        ),
        throwsA(isA<FanqiePaused>()),
      );
      expect(calls, 1);
    },
  );

  test('cancel waiting item without interrupting active publication', () async {
    final provider = ProviderContainer(
      overrides: [fanqieContentProvider.overrideWithValue(client)],
    );
    addTearDown(provider.dispose);
    final queue = provider.read(readerTasksProvider.notifier);
    final book = await client.detail('123');
    await queue.enqueue(ReaderSite.fanqie, book, ReaderAction.epub);
    await queue.enqueue(ReaderSite.fanqie, book, ReaderAction.txt);
    final jobs = provider.read(readerTasksProvider);
    expect(jobs.length, 2);
    await queue.cancelWaiting(jobs.last.id);
    expect((await DownloadHistory.readRecord(jobs.last.id))['status'], '已取消');
    for (
      var n = 0;
      n < 1000 && provider.read(readerTasksProvider).isNotEmpty;
      n++
    ) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(provider.read(readerTasksProvider), isEmpty);
    expect(await DownloadHistory.verifiedPath(jobs.first.id), isNotNull);
    expect(await DownloadHistory.existingPath(jobs.last.id), isNull);
    expect(seen.length, 121);
  });
}
