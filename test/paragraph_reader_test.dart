import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/enhanced/reviews/review.dart';
import 'package:swiftcat_downloader/enhanced/library/reading_state.dart';
import 'package:swiftcat_downloader/ui/screens/paragraph_reader_screen.dart';
import 'package:swiftcat_downloader/ui/screens/review_tools_body.dart';
import 'package:swiftcat_downloader/ui/screens/review_tools_screen_native.dart';

String bodyJson({List<String>? paragraphs}) => jsonEncode({
  'bookId': 'b', 'title': 'Reading test', 'chapters': [
    {'id': 'c1', 'title': 'Chapter one', 'paragraphs': paragraphs ?? ['First paragraph', 'Second paragraph']},
    {'id': 'c2', 'title': 'Chapter two', 'paragraphs': ['Other chapter paragraph']},
  ],
});

Review paragraphReview(String text, {String? bookId = 'b', String chapterId = 'c1', ReviewAnchor? anchor}) => Review(
  type: ReviewType.paragraph, bookId: bookId, chapterId: chapterId,
  body: text, anchor: anchor ?? ReviewAnchor(index: 0, text: 'First paragraph'),
);

Future<void> click(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Finder readerList(String chapter) => find.byKey(PageStorageKey(('b', chapter)));

Future<void> mountReader(WidgetTester tester, List<Review> reviews, {List<String>? paragraphs}) async {
  await tester.pumpWidget(MaterialApp(home: ParagraphReaderScreen(
    body: ReviewToolsBody.parse(bodyJson(paragraphs: paragraphs)), reviews: reviews,
  )));
  await tester.pumpAndSettle();
}

Future<void> switchChapter(WidgetTester tester, String title) async {
  await tester.tap(find.byType(DropdownButton<String>));
  await tester.pumpAndSettle();
  await tester.tap(find.text(title).last);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('saved chapter, hidden comments and bookmark are restored', (tester) async {
    final saves = <ReadingState>[];
    await tester.pumpWidget(MaterialApp(home: ParagraphReaderScreen(
      body: ReviewToolsBody.parse(bodyJson()), reviews: [
        paragraphReview('local', chapterId: 'c2', anchor: ReviewAnchor(index: 0, text: 'Other chapter paragraph')),
      ],
      initialProgress: const ReadingState(chapterId: 'c2', showComments: false),
      onSave: (value) async { saves.add(value); },
    )));
    await tester.pumpAndSettle();
    expect(readerList('c2'), findsOneWidget);
    expect(find.byIcon(Icons.chat_bubble_outline), findsNothing);
    await click(tester, find.byTooltip('添加本章书签'));
    expect(saves.last.bookmarks.containsKey('c2'), isTrue);
    expect(saves.last.showComments, isFalse);
    await click(tester, find.byTooltip('沉浸阅读'));
    expect(find.byTooltip('退出沉浸阅读'), findsOneWidget);
    await click(tester, find.byTooltip('退出沉浸阅读'));
    expect(find.byTooltip('沉浸阅读'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('two located comments produce one bubble on their paragraph, none on empty paragraph', (tester) async {
    await mountReader(tester, [paragraphReview('first review'), paragraphReview('second review')]);
    final bubble = find.byTooltip('第 1 段，2 条评论');
    expect(bubble, findsOneWidget);
    expect(find.byIcon(Icons.chat_bubble_outline), findsOneWidget);
    expect(find.byTooltip('第 2 段，0 条评论'), findsNothing);
    expect(find.descendant(of: bubble, matching: find.text('2')), findsOneWidget);
    await click(tester, bubble);
    expect(find.text('第 1 段评论（2）'), findsOneWidget);
    expect(find.text('first review'), findsOneWidget);
    expect(find.text('second review'), findsOneWidget);
    await click(tester, find.byTooltip('关闭评论，返回正文'));
    expect(find.text('第 1 段评论（2）'), findsNothing);
    expect(bubble, findsOneWidget);
  });

  testWidgets('no comments still renders body and chapter navigation without zero-count bubbles', (tester) async {
    await mountReader(tester, []);
    expect(find.textContaining('First paragraph', findRichText: true), findsOneWidget);
    expect(find.byIcon(Icons.chat_bubble_outline), findsNothing);
    await click(tester, find.text('书评 0'));
    expect(find.text('暂无评论'), findsOneWidget);
    await click(tester, find.byTooltip('关闭评论，返回正文'));
    await switchChapter(tester, 'Chapter two');
    expect(readerList('c2'), findsOneWidget);
    expect(find.textContaining('Other chapter paragraph', findRichText: true), findsOneWidget);
    expect(find.byIcon(Icons.chat_bubble_outline), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('unlocated and ambiguous comments appear only in unlocated panel, never guessed bubbles', (tester) async {
    await mountReader(tester, [
      paragraphReview('changed review', anchor: ReviewAnchor(index: 0, text: 'removed')),
      paragraphReview('ambiguous review', anchor: ReviewAnchor(index: 1, text: 'repeat')),
      Review(type: ReviewType.paragraph, bookId: 'b', chapterId: 'c1', body: 'anchorless review'),
    ], paragraphs: ['First paragraph', 'repeat', 'repeat']);
    expect(find.byIcon(Icons.chat_bubble_outline), findsNothing);
    await click(tester, find.text('未定位 3'));
    expect(find.text('未定位评论（3）'), findsOneWidget);
    // Scroll the panel itself to verify every record, including lazy-built rows.
    for (final text in ['changed review', 'ambiguous review', 'anchorless review']) {
      await tester.scrollUntilVisible(find.text(text), 150,
        scrollable: find.descendant(
          of: find.byKey(const ValueKey('reader-review-panel-list')),
          matching: find.byWidgetPredicate((widget) => widget is Scrollable &&
              widget.axisDirection == AxisDirection.down)).first);
      expect(find.text(text), findsOneWidget);
    }
    await click(tester, find.byTooltip('关闭评论，返回正文'));
    expect(find.byIcon(Icons.chat_bubble_outline), findsNothing);
  });

  testWidgets('foreign and missing book IDs cannot contribute to paragraph or unlocated counts', (tester) async {
    await mountReader(tester, [paragraphReview('own review'),
      paragraphReview('foreign review', bookId: 'other'),
      paragraphReview('missing book review', bookId: null)]);
    expect(find.byTooltip('第 1 段，1 条评论'), findsOneWidget);
    expect(find.text('未定位 0'), findsOneWidget);
    await click(tester, find.byTooltip('第 1 段，1 条评论'));
    expect(find.text('own review'), findsOneWidget);
    expect(find.text('foreign review'), findsNothing);
    expect(find.text('missing book review'), findsNothing);
  });

  for (final width in [390.0, 900.0]) {
    testWidgets('close comments preserves nonzero body offset and visible position at width $width', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 844);
      addTearDown(tester.view.reset);
      final paragraphs = List.generate(70, (i) => 'Paragraph $i: enough unique body text to exercise real scrolling.');
      await mountReader(tester, [paragraphReview('scrolled review', anchor: ReviewAnchor.capture(paragraphs, 24))], paragraphs: paragraphs);
      final list = readerList('c1');
      final bubble = find.byTooltip('第 25 段，1 条评论');
      await tester.scrollUntilVisible(bubble, 250,
        scrollable: find.descendant(of: list, matching: find.byType(Scrollable)));
      await tester.pumpAndSettle();
      final controller = tester.widget<ListView>(list).controller!;
      final offset = controller.offset;
      final position = tester.getTopLeft(bubble);
      expect(offset, greaterThan(0));
      await tester.tap(bubble);
      await tester.pumpAndSettle();
      expect(find.text('scrolled review'), findsOneWidget);
      expect(find.byType(width < 720 ? BottomSheet : Dialog), findsOneWidget);
      await click(tester, find.byTooltip('关闭评论，返回正文'));
      expect(controller.offset, closeTo(offset, .01));
      expect(tester.getTopLeft(bubble).dy, closeTo(position.dy, .01));
      expect(tester.getTopLeft(bubble).dx, closeTo(position.dx, .01));
      expect(find.text('scrolled review'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('chapter switch changes paragraph groups and restores previous chapter scroll position', (tester) async {
    final paragraphs = List.generate(60, (i) => 'Chapter one paragraph $i');
    await mountReader(tester, [
      paragraphReview('chapter one review', anchor: ReviewAnchor.capture(paragraphs, 20)),
      paragraphReview('chapter two review', chapterId: 'c2', anchor: ReviewAnchor(index: 0, text: 'Other chapter paragraph')),
    ], paragraphs: paragraphs);
    final firstBubble = find.byTooltip('第 21 段，1 条评论');
    await tester.scrollUntilVisible(firstBubble, 250,
      scrollable: find.descendant(of: readerList('c1'), matching: find.byType(Scrollable)));
    await tester.pumpAndSettle();
    final offset = tester.widget<ListView>(readerList('c1')).controller!.offset;
    final y = tester.getTopLeft(firstBubble).dy;
    expect(offset, greaterThan(0));
    await switchChapter(tester, 'Chapter two');
    expect(readerList('c1'), findsNothing);
    expect(readerList('c2'), findsOneWidget);
    expect(tester.widget<ListView>(readerList('c2')).controller!.offset, 0);
    await click(tester, find.byTooltip('第 1 段，1 条评论'));
    expect(find.text('chapter two review'), findsOneWidget);
    expect(find.text('chapter one review'), findsNothing);
    await click(tester, find.byTooltip('关闭评论，返回正文'));
    await switchChapter(tester, 'Chapter one');
    expect(tester.widget<ListView>(readerList('c1')).controller!.offset, closeTo(offset, .01));
    expect(tester.getTopLeft(firstBubble).dy, closeTo(y, .01));
    await click(tester, firstBubble);
    expect(find.text('chapter one review'), findsOneWidget);
    expect(find.text('chapter two review'), findsNothing);
  });
  testWidgets('body-only import opens reader without requiring comments or EPUB metadata', (tester) async {
    await tester.pumpWidget(MaterialApp(home: ReviewToolsScreen(pickJson: () async => bodyJson())));
    expect(find.byKey(const ValueKey('open-paragraph-reader')), findsNothing);
    await click(tester, find.text('可选：导入正文 JSON'));
    expect(find.textContaining('无评论也可阅读'), findsOneWidget);
    await click(tester, find.byKey(const ValueKey('open-paragraph-reader')));
    final reader = tester.widget<ParagraphReaderScreen>(find.byType(ParagraphReaderScreen));
    expect(reader.body.bookId, 'b');
    expect(reader.reviews, isEmpty);
    expect(find.textContaining('First paragraph', findRichText: true), findsOneWidget);
    expect(find.byIcon(Icons.chat_bubble_outline), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('filtering another book preserves body reading but never attaches foreign comments', (tester) async {
    final inputs = [jsonEncode({'version': 1, 'reviews': [
      paragraphReview('own review').toJson(),
      paragraphReview('foreign review', bookId: 'other').toJson(),
    ]}), bodyJson()];
    await tester.pumpWidget(MaterialApp(home: ReviewToolsScreen(pickJson: () async => inputs.removeAt(0))));
    await click(tester, find.text('选择评论 JSON'));
    final field = find.byWidgetPredicate((w) => w is DropdownButtonFormField<int> &&
      w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('书籍 ID:'));
    await click(tester, field);
    await tester.tap(find.text('other').last);
    await tester.pumpAndSettle();
    await click(tester, find.text('可选：导入正文 JSON'));
    expect(find.textContaining('书籍 other / 章节 全部，当前筛选 1 条'), findsOneWidget);
    await click(tester, find.byKey(const ValueKey('open-paragraph-reader')));
    final reader = tester.widget<ParagraphReaderScreen>(find.byType(ParagraphReaderScreen));
    expect(reader.body.bookId, 'b');
    expect(reader.reviews.single.bookId, 'other');
    expect(find.textContaining('First paragraph', findRichText: true), findsOneWidget);
    expect(find.byIcon(Icons.chat_bubble_outline), findsNothing);
    expect(find.text('未定位 0'), findsOneWidget);
  });

  testWidgets('reader receives all selected comments, not preview page or other chapters', (tester) async {
    final inputs = [jsonEncode({'version': 1, 'reviews': [
      for (var i = 0; i < 35; i++) paragraphReview('selected $i').toJson(),
      paragraphReview('excluded chapter', chapterId: 'c2').toJson(),
      paragraphReview('excluded book', bookId: 'other').toJson(),
    ]}), bodyJson()];
    await tester.pumpWidget(MaterialApp(home: ReviewToolsScreen(pickJson: () async => inputs.removeAt(0))));
    await click(tester, find.text('选择评论 JSON'));
    for (final filter in {'书籍 ID': 'b', '章节 ID': 'c1'}.entries) {
      final field = find.byWidgetPredicate((w) => w is DropdownButtonFormField<int> &&
        w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('${filter.key}:'));
      await click(tester, field);
      await tester.tap(find.text(filter.value).last);
      await tester.pumpAndSettle();
    }
    await click(tester, find.text('可选：导入正文 JSON'));
    expect(find.textContaining('书籍 b / 章节 c1，当前筛选 35 条'), findsOneWidget);
    await click(tester, find.byKey(const ValueKey('open-paragraph-reader')));
    final reader = tester.widget<ParagraphReaderScreen>(find.byType(ParagraphReaderScreen));
    expect(reader.reviews, hasLength(35));
    expect(reader.reviews.every((r) => r.bookId == 'b' && r.chapterId == 'c1'), isTrue);
    expect(reader.body.chapters.keys, ['c1', 'c2']);
    expect(find.byTooltip('第 1 段，35 条评论'), findsOneWidget);
    await switchChapter(tester, 'Chapter two');
    expect(find.textContaining('Other chapter paragraph', findRichText: true), findsOneWidget);
    expect(find.byIcon(Icons.chat_bubble_outline), findsNothing);
    await switchChapter(tester, 'Chapter one');
    expect(find.byTooltip('第 1 段，35 条评论'), findsOneWidget);
  });
}
