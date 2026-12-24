import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:swiftcat_downloader/enhanced/download/download_epub.dart';
import 'package:swiftcat_downloader/enhanced/download/download_history_native.dart';
import 'package:swiftcat_downloader/enhanced/download/epub_review_recovery.dart';
import 'package:swiftcat_downloader/enhanced/download/epub_source_snapshot.dart';
import 'package:swiftcat_downloader/enhanced/reviews/incremental_recovery.dart';
import 'package:swiftcat_downloader/enhanced/reviews/incremental_review_epub.dart';
import 'package:swiftcat_downloader/enhanced/reviews/long_review_store.dart';
import 'package:swiftcat_downloader/enhanced/reviews/review.dart';
import 'package:swiftcat_downloader/models/book.dart';
import '../tool/export_download_sample.dart' show fixturePng;

void main() {
  late Directory root;
  late LongReviewStore store;
  setUp(() async {
    sqfliteFfiInit();
    root = await Directory.systemTemp.createTemp('maofan-commit-');
    EpubSourceSnapshot.configureDirectory(root.path);
    store = await LongReviewStore.open(
      databaseFactoryFfi,
      '${root.path}/reviews.sqlite',
    );
  });
  tearDown(() async {
    await store.close();
    await root.delete(recursive: true);
  });

  Review note(
    String id, {
    String book = 'other',
    String source = 'qimao-response',
  }) => Review(
    id: id,
    bookId: book,
    chapterId: 'a',
    source: source,
    type: ReviewType.paragraph,
    anchor: ReviewAnchor(index: 0, text: '正文'),
    body: '留言$id',
  );

  test(
    'restore committed SQLite batches even before JSONL publication and isolate damage',
    () async {
      final round = await root.createTemp('.rc17-online-');
      final db = await LongReviewStore.open(
        databaseFactoryFfi,
        '${round.path}/round.sqlite',
      );
      await db.add(List.generate(251, (i) => note('$i')));
      await db.close();
      final damaged = await root.createTemp('.rc17-online-');
      await File('${damaged.path}/round.jsonl').writeAsString('malformed');
      final different = await root.createTemp('.rc17-online-');
      await File(
        '${different.path}/round.jsonl',
      ).writeAsString(jsonEncode(note('x', book: 'another').toJson()));
      final copy = await root.createTemp('.rc17-online-');
      await File(
        '${copy.path}/round.jsonl',
      ).writeAsString(jsonEncode(note('1').toJson()));
      final result = await IncrementalRoundRecovery.restore(
        root,
        'other',
        store,
      );
      expect(result, (rounds: 2, inserted: 251, damaged: 1));
      expect(await store.count('other'), 251);
      expect(await store.count('another'), 0);
      expect(await different.exists(), isTrue);
      expect(await damaged.exists(), isTrue);
      expect(await round.exists(), isFalse);
      expect(
        (await IncrementalRoundRecovery.restore(root, 'other', store)).inserted,
        0,
      );
    },
  );

  test('valid JSONL prefix cannot hide committed SQLite rows', () async {
    final dir = await root.createTemp('.rc17-online-');
    final db = await LongReviewStore.open(
      databaseFactoryFfi,
      '${dir.path}/round.sqlite',
    );
    await db.add(List.generate(253, (i) => note('$i')));
    await db.close();
    await File(
      '${dir.path}/round.jsonl',
    ).writeAsString(jsonEncode(note('0').toJson()));
    final result = await IncrementalRoundRecovery.restore(root, 'other', store);
    expect(result, (rounds: 1, inserted: 253, damaged: 0));
    expect(await store.count('other'), 253);
    expect(await dir.exists(), isFalse);
    expect(
      (await IncrementalRoundRecovery.restore(root, 'other', store)).rounds,
      0,
    );
  });

  test(
    'conflicting JSONL and SQLite are isolated before any recovery write',
    () async {
      final dir = await root.createTemp('.rc17-online-');
      final db = await LongReviewStore.open(
        databaseFactoryFfi,
        '${dir.path}/round.sqlite',
      );
      await db.add([note('one'), note('two')]);
      await db.close();
      await File(
        '${dir.path}/round.jsonl',
      ).writeAsString(jsonEncode(note('one', book: 'different').toJson()));
      final result = await IncrementalRoundRecovery.restore(
        root,
        'other',
        store,
      );
      expect(result, (rounds: 0, inserted: 0, damaged: 1));
      expect(await store.count('other'), 0);
      expect(await dir.list().length, greaterThanOrEqualTo(2));
    },
  );

  test('cleanup leaves unfamiliar files and active rounds intact', () async {
    final dir = await root.createTemp('.rc17-merge-');
    final extra = await File('${dir.path}/keep.epub').writeAsString('local');
    final known = await root.createTemp('.rc17-merge-');
    await File('${known.path}/book.epub').writeAsString('pending');
    await IncrementalReviewEpub.purgeStaging(root);
    expect(await known.exists(), isTrue);
    await IncrementalReviewEpub.purgeStaging(
      root,
      now: DateTime.now().add(const Duration(days: 2)),
    );
    expect(await known.exists(), isFalse);
    expect(await extra.readAsString(), 'local');
  });

  for (final source in ['qimao-response', 'fanqie']) {
    test(
      '$source verifies written counts and recovers only the exact renamed output',
      () async {
        final name = source == 'fanqie' ? 'fanqie:123' : '123';
        final book = Book(
          bookId: name,
          title: '测试',
          author: '原创',
          intro: '',
          wordsNum: 2,
          tags: '',
          imgUrl: '',
          catalog: [BookChapter(id: 'a', title: '第一章', sort: 1)],
        );
        const chapters = {'a': '正文'};
        const settings = DownloadEpubOptions(
          bookReviews: false,
          paragraphReviews: false,
        );
        final initial = buildDownloadEpub(book, chapters, options: settings);
        final original = await File(
          '${root.path}/base.epub',
        ).writeAsBytes(initial.bytes);
        await EpubSourceSnapshot.save(
          initial.bytes,
          EpubSourceSnapshot(book, chapters, settings, null),
        );
        final baseline = await EpubSourceSnapshot.open(original.path);
        final text = Review(
          type: ReviewType.book,
          id: 'same',
          source: source,
          bookId: name,
          body: '书评',
        );
        final para = note('same', book: name, source: source);
        final rating = Review(
          type: ReviewType.book,
          id: 'vote',
          source: source,
          bookId: name,
          rating: 3,
        );
        final invalid = Review(
          type: ReviewType.book,
          id: 'empty',
          source: source,
          bookId: name,
          rating: 5,
        );
        final image = fixturePng(20, 13);
        await store.add([rating, text, para, invalid]);
        final target = File('${root.path}/result.epub');
        final record = {
          'source': source == 'fanqie' ? 'fanqie' : 'qimao',
          'bookId': name,
          'path': target.path,
          'requestedChapters': 1,
        };
        final commit = await IncrementalCommit.begin(
          record,
          supportDirectory: root,
        );
        final report = await IncrementalReviewEpub.merge(
          store,
          baseline,
          original,
          target,
          imageAttachments: {
            for (final r in [para, text])
              IncrementalReviewEpub.imageIdentity(r): [image],
          },
          beforeCommit: (r, hash) async {
            await commit.prepare(r, hash);
            expect(await target.exists(), isFalse);
            expect(
              await DownloadHistory.recoverPreparedOutput(
                commit.id,
                supportDirectory: root,
              ),
              isFalse,
            );
          },
        );
        expect(report.added, 3);
        expect(report.unlocated, 1);
        expect(report.allCovered, isFalse);
        expect(report.verified, {
          'rc17BookTexts': 1,
          'rc17Ratings': 1,
          'rc17ParagraphRows': 1,
          'rc17Legacy': 0,
          'rc17BookImages': 1,
          'rc17ParagraphImages': 1,
        });
        final bytes = await target.readAsBytes();
        final read = EpubReviewRecovery.read(bytes, book);
        expect(read.media.reviewCount, 2);
        expect(read.audit.bookRatingRows, 1);
        await commit
            .failed(); // quit after rename but before final history update
        expect(
          (await DownloadHistory.list(supportDirectory: root)).single['status'],
          '待确认文件',
        );
        await target.writeAsBytes([...bytes]..last = bytes.last ^ 1);
        expect(
          await DownloadHistory.recoverPreparedOutput(
            commit.id,
            supportDirectory: root,
          ),
          isFalse,
        );
        await target.writeAsBytes(bytes);
        await commit.finish();
        await commit.finish();
        final done = (await DownloadHistory.list(
          supportDirectory: root,
        )).single;
        expect(done['status'], '部分完成');
        expect(done['metrics']['rc17Ratings'], 1);
        expect(
          await DownloadHistory.verifiedPath(commit.id, supportDirectory: root),
          target.path,
        );
        expect(await original.readAsBytes(), initial.bytes);
        final aborted = File('${root.path}/aborted.epub');
        var cancel = false;
        await expectLater(
          IncrementalReviewEpub.merge(
            store,
            baseline,
            original,
            aborted,
            cancelled: () => cancel,
            beforeCommit: (r, digest) async {
              cancel = true;
            },
          ),
          throwsStateError,
        );
        expect(await aborted.exists(), isFalse);
        expect(await store.count(name), 4);
      },
    );
  }
}
