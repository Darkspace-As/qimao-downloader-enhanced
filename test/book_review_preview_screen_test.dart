import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/enhanced/reviews/review.dart';
import 'package:swiftcat_downloader/ui/screens/book_review_preview_screen.dart';

void main() {
  for (final size in [const Size(320, 600), const Size(844, 390), const Size(1024, 768)]) {
    testWidgets('preview handles $size with large text in dark mode', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(theme: ThemeData.dark(), home: MediaQuery(
        data: MediaQueryData(size: size, textScaler: const TextScaler.linear(2)),
        child: BookReviewPreviewScreen(title: '原创书籍', source: '番茄', status: '达到本次收录目标',
          received: 3, target: 1, rows: [Review(type: ReviewType.book, id: 'r', rating: 1)]))));
      await tester.pumpAndSettle();
      expect(find.text('已接受'), findsOneWidget);
      expect(find.textContaining('来源总数未知'), findsOneWidget);
      expect(find.textContaining('收到 3 条'), findsOneWidget);
      final progress = tester.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator));
      expect(progress.value, 1);
      expect(progress.semanticsValue, contains('已接受 1 条'));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('zero source results do not display empty filter controls', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: BookReviewPreviewScreen(
      title: '原创', source: '番茄', rows: [], reportedTotal: 0, status: '来源明确结束')));
    expect(find.text('来源报告 0 条评价'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('返回书籍详情'), findsOneWidget);
  });

  testWidgets('review preview filters text locally and reports available metadata', (tester) async {
    await tester.pumpWidget(MaterialApp(home: BookReviewPreviewScreen(
      title: '原创测试', source: '番茄', status: '来源明确结束', target: 20, pages: 2,
      duplicates: 1, reportedTotal: 10, rows: [
        Review(type: ReviewType.book, id: 'a', body: '原创甲', likes: 0),
        Review(type: ReviewType.book, id: 'b', body: '原创乙', likes: 8, time: DateTime.utc(2026, 12, 1)),
        Review(type: ReviewType.book, id: 'c', rating: 2),
      ],
    )));
    expect(find.text('已知点赞 2/3 · 已知发布时间 1/3'), findsOneWidget);
    expect(find.textContaining('来源报告 10'), findsOneWidget);
    expect(find.text('显示 3 条'), findsOneWidget);
    await tester.tap(find.text('仅文字'));
    await tester.pumpAndSettle();
    expect(find.text('显示 2 条'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '原创乙');
    await tester.pumpAndSettle();
    expect(find.text('显示 1 条'), findsOneWidget);
    expect(find.text('原创甲'), findsNothing);
    await tester.enterText(find.byType(TextField), '不存在');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('清除筛选'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('清除筛选'));
    await tester.pumpAndSettle();
    expect(find.text('显示 3 条'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
