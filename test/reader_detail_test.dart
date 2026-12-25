import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/main.dart' show appTheme;
import 'package:swiftcat_downloader/providers/theme_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:swiftcat_downloader/models/book.dart';
import 'package:swiftcat_downloader/providers/book_provider.dart';
import 'package:swiftcat_downloader/providers/reader_tasks.dart';
import 'package:swiftcat_downloader/ui/widgets/reader_book_detail.dart';
import 'package:swiftcat_downloader/ui/screens/account_screen.dart';
import 'package:swiftcat_downloader/enhanced/download/qimao_review_data.dart';
import 'package:swiftcat_downloader/enhanced/download/fanqie_service_client.dart';
import 'package:swiftcat_downloader/enhanced/reviews/review.dart';

void main() {
  test('native prominent book button preserves contrast across palettes', () {
    for (final palette in AppPalette.values) {
      for (final brightness in Brightness.values) {
        final primary = appTheme(palette, brightness).colorScheme.primary;
        final tint = bookActionTint(primary);
        final actual = Color(tint.toARGB32());
        expect(
          1.05 / (actual.computeLuminance() + 0.05),
          greaterThan(6),
          reason: '${palette.name} ${brightness.name}',
        );
        if (primary.computeLuminance() <= .11) {
          expect(actual.toARGB32(), primary.toARGB32());
        }
      }
    }
    for (final seed in [Colors.white, Colors.yellow, Colors.cyanAccent]) {
      expect(bookActionTint(seed).computeLuminance(), lessThanOrEqualTo(.11));
    }
  });

  final book = Book(
    bookId: '123',
    title: '山海',
    author: '一叶',
    category: '随笔',
    intro: '完整简介',
    imgUrl: '',
    wordsNum: 90120,
    tags: '原创、故事',
    publicationStatus: '已完结',
    scoreText: '9.3',
    evaluationCount: '42',
    catalog: [
      for (var i = 1; i <= 121; i++)
        BookChapter(id: '$i', sort: i, title: '第$i章'),
    ],
  );
  final body = '山海之间的故事。' * 18;
  for (final site in ReaderSite.values) {
    for (final size in [
      const Size(375, 812),
      const Size(1024, 768),
      const Size(740, 360),
      const Size(320, 640),
    ]) {
      testWidgets(
        'detail ${site.label} $size loads metadata, browses full catalog and reviews without downloading',
        (tester) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = size;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final calls = <String>[];
          final client = FanqieServiceClient((path, q) async {
            calls.add(path);
            expect(q['count'], '2');
            return {
              'book_id': '123',
              'scope': 'book_reviews',
              'has_more': false,
              'total': 2,
              'comments': [
                {'comment_id': 't', 'text': body},
                {'comment_id': 'v', 'score': 2},
              ],
            };
          }, interval: Duration.zero);
          final container = ProviderContainer(
            overrides: [
              reviewConsentProvider.overrideWith((ref) async => true),
              previewLimitProvider.overrideWith((ref) async => 2),
              fanqieContentProvider.overrideWithValue(client),
            ],
          );
          addTearDown(container.dispose);
          container.read(qimaoReviewSessionsProvider.notifier).state = {
            '123': QimaoReviewSession(
              bookReviews:
                  QimaoBookReviews(const BookEvaluation(commentCount: 2), [
                    Review(type: ReviewType.book, id: 't', body: body),
                    Review(type: ReviewType.book, id: 'v', rating: 2),
                  ]),
            ),
          };
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                theme: ThemeData(
                  brightness: size.width > 600
                      ? Brightness.dark
                      : Brightness.light,
                ),
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    textScaler: TextScaler.linear(size.width == 320 ? 1.8 : 1),
                  ),
                  child: child!,
                ),
                home: ReaderBookDetail(book: book, site: site),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('山海'), findsOneWidget);
          expect(find.textContaining('9.3'), findsOneWidget);
          expect(find.textContaining('暂未取得读者评价'), findsNothing);
          if (size.width == 375) {
            final y = tester.getCenter(find.text('整本 EPUB')).dy;
            for (final label in ['下载书评', '下载段评']) {
              expect(tester.getCenter(find.text(label)).dy, closeTo(y, 2));
            }
          }
          for (final label in ['整本 EPUB', '下载书评', '下载段评']) {
            expect(find.text(label), findsOneWidget);
          }
          Future<void> tap(String label) async {
            final f = find.text(label);
            await tester.ensureVisible(f);
            await tester.pumpAndSettle();
            await tester.tap(f);
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
          }

          await tap('完整目录');
          await tester.enterText(find.byType(TextField), '121');
          await tester.pumpAndSettle();
          expect(find.text('第121章'), findsOneWidget);
          await tester.pageBack();
          await tester.pumpAndSettle();
          if (site == ReaderSite.qimao) {
            expect(find.textContaining('已载入 2 条评价'), findsOneWidget);
          }
          await tap('展开全文');
          await tap('查看全部已载入书评（2）');
          expect(find.text('${site.label}书评预览'), findsOneWidget);
          expect(container.read(readerTasksProvider), isEmpty);
          expect(calls, site == ReaderSite.qimao ? [] : ['/api/comment']);
        },
      );
    }
  }
  testWidgets('missing platform auth has no credential input or mock login', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [reviewConsentProvider.overrideWith((ref) async => false)],
        child: const MaterialApp(home: AccountScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('暂未接入平台登录 · 无本地会话'), findsNWidgets(2));
    expect(find.byType(TextField), findsNothing);
    expect(find.byType(SwitchListTile), findsOneWidget);
  });
}
