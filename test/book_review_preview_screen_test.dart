import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/enhanced/reviews/review.dart';
import 'package:swiftcat_downloader/ui/screens/book_review_preview_screen.dart';

void main() {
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
    expect(tester.takeException(), isNull);
  });
}
