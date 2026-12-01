import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:swiftcat_downloader/enhanced/download/download_epub.dart';
import 'package:swiftcat_downloader/enhanced/reviews/review.dart';
import 'package:swiftcat_downloader/models/book.dart';
import 'package:swiftcat_downloader/providers/book_provider.dart';
import 'package:swiftcat_downloader/ui/screens/qimao_evaluation_screen.dart';

void main() {
  testWidgets('evaluation preserves display counts and browses task reviews without network', (tester) async {
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final book = Book(bookId: 'fixture', title: '原创书', author: '原创作者',
      intro: '', wordsNum: 0, tags: '', imgUrl: '');
    final data = DownloadReviewData(
      evaluationFields: const {'评分': '9.5', '评价人数': '1.3万人评价',
        '评价评论数': '12590', '好评率（来源值）': '86'},
      reviews: [
        Review(type: ReviewType.book, bookId: book.bookId, body: '原创低赞书评', nickname: '甲', likes: 1),
        Review(type: ReviewType.book, bookId: book.bookId, body: '原创高赞书评', nickname: '乙', likes: 9),
      ],
      sourceWarnings: const ['测试来源部分取得'],
    );
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.read(qimaoEvaluationCacheProvider.notifier).state = {book.bookId: data.evaluationFields};
    container.read(qimaoTaskReviewsProvider.notifier).state = {book.bookId: data};
    await tester.pumpWidget(UncontrolledProviderScope(container: container,
      child: MaterialApp(home: QimaoEvaluationScreen(book: book))));
    await tester.pumpAndSettle();
    expect(find.text('9.5'), findsOneWidget);
    expect(find.text('1.3万人评价'), findsOneWidget);
    final task = find.text('最近下载任务（2）');
    // Scope scrolling to the evaluation page's outer ListView. Text fields
    // have their own Scrollables, so an unscoped finder is ambiguous.
    final pageScroll = find.descendant(
      of: find.byType(ListView),
      matching: find.byType(Scrollable),
    ).first;
    await tester.scrollUntilVisible(task, 300, scrollable: pageScroll);
    await tester.tap(task);
    await tester.pumpAndSettle();
    expect(find.text('测试来源部分取得'), findsOneWidget);
    final sort = find.text('点赞排序');
    await tester.ensureVisible(sort);
    await tester.tap(sort);
    await tester.pumpAndSettle();
    final search = find.widgetWithText(TextField, '搜索已载入评论');
    await tester.ensureVisible(search);
    await tester.enterText(search, '高赞');
    await tester.pumpAndSettle();
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('匹配 1 条'));
    expect(find.text('匹配 1 条'), findsOneWidget);
    expect(find.text('原创高赞书评'), findsOneWidget);
    expect(find.text('原创低赞书评'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
