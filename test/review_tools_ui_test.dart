import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/enhanced/reviews/review.dart';
import 'package:swiftcat_downloader/ui/screens/review_tools_body.dart';
import 'package:swiftcat_downloader/ui/screens/review_tools_screen_native.dart';
import 'package:swiftcat_downloader/ui/screens/review_tools_screen_stub.dart' as web;

void main() {
  test('body adapter preserves CRLF empty paragraphs and chapter IDs', () {
    final body = ReviewToolsBody.parse(jsonEncode({
      'bookId': 'b', 'chapters': [{'id': 'c', 'content': 'one\r\n\r\ntwo\rthree'}],
    }));
    expect(body.chapters['c'], ['one', '', 'two', 'three']);
    expect(() => body.chapters['c']!.add('x'), throwsUnsupportedError);
  });

  test('body adapter rejects duplicate IDs and conflicting representations', () {
    for (final chapters in [
      [{'id': 'c', 'content': 'a'}, {'id': 'c', 'content': 'b'}],
      [{'id': 'c', 'content': 'a', 'paragraphs': ['a']}],
      [{'id': 'c', 'paragraphs': [1]}],
    ]) {
      expect(() => ReviewToolsBody.parse(jsonEncode({'bookId': 'b', 'chapters': chapters})),
        throwsFormatException);
    }
  });

  Future<void> click(WidgetTester tester, String label) async {
    final finder = find.text(label).first;
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets('import counts, issues, chapter filter and actual JSON/Markdown bytes', (tester) async {
    String? name;
    Uint8List? saved;
    final input = jsonEncode({'version': 1, 'reviews': [
      {'type': 'book', 'bookId': 'b', 'body': 'book text'},
      {'type': 'chapter', 'bookId': 'b', 'chapterId': 'c', 'body': '<script>hi</script>'},
      {'type': 'paragraph', 'bookId': 'b', 'chapterId': 'd', 'body': 'paragraph text'},
      {'type': 'invalid'},
    ]});
    await tester.pumpWidget(MaterialApp(home: ReviewToolsScreen(
      pickJson: () async => input,
      saveBytes: (n, bytes) async { name = n; saved = bytes; return '/local/$n'; },
    )));
    await click(tester, '选择评论 JSON');
    expect(find.text('book 1 · chapter 1 · paragraph 1'), findsOneWidget);
    expect(find.text('异常 issues (1)'), findsOneWidget);
    await click(tester, '异常 issues (1)');
    expect(find.textContaining('reviews[3]'), findsOneWidget);
    final chapter = find.byWidgetPredicate((w) => w is DropdownButtonFormField<int> &&
      w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('章节 ID:'));
    await tester.ensureVisible(chapter);
    await tester.tap(chapter);
    await tester.pumpAndSettle();
    await tester.tap(find.text('c').last);
    await tester.pumpAndSettle();
    await click(tester, 'JSON 保存到文件');
    expect(name, 'reviews.json');
    final rows = (jsonDecode(utf8.decode(saved!)) as Map)['reviews'] as List;
    expect(rows.length, 1);
    expect(rows.single['chapterId'], 'c');
    await click(tester, 'Markdown 保存到文件');
    expect(name, 'reviews.md');
    expect(utf8.decode(saved!), isNot(contains('<script>')));
    expect(utf8.decode(saved!), contains('&#60;'));
  });

  testWidgets('body import runs real anchors and produces EPUB bytes', (tester) async {
    final anchors = [
      ReviewAnchor.capture(['unique'], 0),
      ReviewAnchor.capture(['repeat'], 0),
      ReviewAnchor.capture(['missing'], 0),
    ];
    final inputs = [
      jsonEncode({'version': 1, 'reviews': [for (final a in anchors)
        Review(type: ReviewType.paragraph, bookId: 'b', chapterId: 'c',
          body: 'review', anchor: a).toJson()]}),
      jsonEncode({'bookId': 'b', 'title': 'Book', 'author': 'Author',
        'chapters': [{'id': 'c', 'title': 'Chapter', 'paragraphs': ['unique', 'repeat', 'repeat']}]}),
    ];
    Uint8List? saved;
    await tester.pumpWidget(MaterialApp(home: ReviewToolsScreen(
      pickJson: () async => inputs.removeAt(0),
      saveBytes: (_, bytes) async { saved = bytes; return '/local/reviews.epub'; },
    )));
    await click(tester, '选择评论 JSON');
    await click(tester, '可选：导入正文 JSON');
    expect(find.text('当前筛选段评定位：matched 1 · ambiguous 1 · unmatched 1'), findsOneWidget);
    await click(tester, 'linked EPUB 保存到文件');
    expect(saved!.take(2), [0x50, 0x4b]);
    expect(find.textContaining('EPUB 警告 ('), findsOneWidget);
  });

  testWidgets('grouped footnotes button exports one count entry for two same-paragraph reviews', (tester) async {
    final anchor = ReviewAnchor.capture(['unique paragraph'], 0);
    final inputs = [
      jsonEncode({'version': 1, 'reviews': [
        for (final text in ['first imported review', 'second imported review'])
          Review(type: ReviewType.paragraph, bookId: 'b', chapterId: 'c',
            body: text, anchor: anchor).toJson(),
      ]}),
      jsonEncode({'bookId': 'b', 'title': 'Book', 'author': 'Author',
        'chapters': [{'id': 'c', 'title': 'Chapter', 'paragraphs': ['unique paragraph']}]}),
    ];
    String? name;
    Uint8List? saved;
    await tester.pumpWidget(MaterialApp(home: ReviewToolsScreen(
      pickJson: () async => inputs.removeAt(0),
      saveBytes: (n, bytes) async { name = n; saved = bytes; return '/local/$n'; },
    )));
    expect(find.text('段评数量脚注 EPUB'), findsNothing);
    await click(tester, '选择评论 JSON');
    await click(tester, '可选：导入正文 JSON');
    expect(find.text('段评数量脚注 EPUB'), findsOneWidget);
    expect(find.textContaining('同一段落只显示一个数量入口'), findsOneWidget);
    expect(find.textContaining('数量为实际导入'), findsOneWidget);
    expect(find.textContaining('阅读器可能显示脚注弹窗或跳转'), findsOneWidget);
    expect(find.textContaining('不保证截图中的弹层效果'), findsOneWidget);
    expect(find.textContaining('在线评论仍不支持'), findsOneWidget);
    await click(tester, '段评数量脚注 EPUB');
    expect(name, 'reviews-groupedFootnotes.epub');
    expect(saved, isNotNull);
    final archive = ZipDecoder().decodeBytes(saved!);
    final chapter = archive.findFile('EPUB/text/chapter-1.xhtml');
    expect(chapter, isNotNull);
    final document = XmlDocument.parse(utf8.decode(chapter!.content));
    const epubNamespace = 'http://www.idpf.org/2007/ops';
    final elements = document.descendants.whereType<XmlElement>();
    final refs = elements.where((e) =>
      e.getAttribute('type', namespace: epubNamespace) == 'noteref').toList();
    final notes = elements.where((e) =>
      e.getAttribute('type', namespace: epubNamespace) == 'footnote').toList();
    expect(refs, hasLength(1));
    expect(notes, hasLength(1));
    expect(refs.single.name.local, 'a');
    expect(refs.single.innerText.trim(), '[段评 2]');
    expect(notes.single.childElements.where((e) => e.name.local == 'article'), hasLength(2));
    expect(refs.single.getAttribute('href'), '#${notes.single.getAttribute('id')}');
    expect(refs.single.parentElement!.innerText, contains('unique paragraph'));
    expect(notes.single.innerText, contains('first imported review'));
    expect(notes.single.innerText, contains('second imported review'));
    expect(find.textContaining('评论导出失败'), findsNothing);
  });

  testWidgets('bad import clears stale export data; cancellation is not success', (tester) async {
    final inputs = [
      '{"version":1,"reviews":[{"type":"book","body":"ok"}]}',
      'not json',
    ];
    await tester.pumpWidget(MaterialApp(home: ReviewToolsScreen(
      pickJson: () async => inputs.removeAt(0), saveBytes: (_, bytes) async => null,
    )));
    await click(tester, '选择评论 JSON');
    await click(tester, 'JSON 保存到文件');
    expect(find.text('已取消保存'), findsOneWidget);
    await click(tester, '选择评论 JSON');
    expect(find.text('合法评论 0 条'), findsOneWidget);
    final button = tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'JSON 保存到文件'));
    expect(button.onPressed, isNull);
  });

  testWidgets('Web fallback explains native support without plugin use', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: web.ReviewToolsScreen()));
    expect(find.textContaining('在线来源尚未确认'), findsOneWidget);
    expect(find.textContaining('原小说导出'), findsOneWidget);
  });
}
