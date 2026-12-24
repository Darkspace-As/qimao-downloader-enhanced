import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/providers/book_provider.dart';
import 'package:swiftcat_downloader/ui/screens/download_center_screen.dart';

Future<void> pumpCenter(WidgetTester tester, Size size,
    Future<List<Map<String, dynamic>>> Function() load) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(ProviderScope(overrides: [
    downloadHistoryLoaderProvider.overrideWithValue(load),
  ], child: MaterialApp(
    theme: size.width > 600 ? ThemeData.dark() : ThemeData.light(),
    home: MediaQuery(data: MediaQueryData(
      size: size, textScaler: const TextScaler.linear(1.8),
      padding: size.width > size.height ? const EdgeInsets.symmetric(horizontal: 44) : EdgeInsets.zero,
    ), child: const DownloadCenterScreen()),
  )));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('iPad task panes keep the recovery filter and search when narrowed', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1194, 834);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ProviderScope(overrides: [
      downloadHistoryLoaderProvider.overrideWithValue(() async => [
        {'recordId':'a','title':'山水原书','source':'qimao','format':'epub',
          'status':'待确认文件','outputCommitVersion':2},
        {'recordId':'b','title':'山水副本','source':'fanqie','format':'epub','status':'部分完成'},
      ]),
    ],child: const MaterialApp(home:DownloadCenterScreen())));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('task-panes')),findsOneWidget);
    await tester.enterText(find.byType(TextField).first,'山水');
    await tester.tap(find.text('待核验'));
    await tester.pumpAndSettle();
    expect(find.text('山水副本'),findsNothing);
    expect(find.text('核验已保存文件'),findsOneWidget);
    tester.view.physicalSize = const Size(375, 800);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('task-panes')),findsNothing);
    expect(find.text('山水'),findsOneWidget);
    expect(find.text('山水副本'),findsNothing);
    await tester.enterText(find.byType(TextField).first,'不存在的书名');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('清除搜索和筛选'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('清除搜索和筛选'));
    await tester.pumpAndSettle();
    expect(find.text('山水副本'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });

  testWidgets('incremental history offers recovery and separates rating and image counts', (tester) async {
    await pumpCenter(tester,const Size(320,640),()async=>[
      for(final pending in [true,false]) {
        'recordId':'inc-$pending','source':'local','format':'epub',
        'title':'本地合并','rc17Incremental':true,'outputCommitVersion':3,
        'status':pending?'待确认文件':'部分完成',
        if(!pending)'existingPath':'/example.epub',
        'metrics':{'rc17OriginalRows':2,'rc17AddedRows':3,'rc17BookTexts':1,
          'rc17Ratings':1,'rc17ParagraphRows':3,'rc17BookImages':1,
          'rc17ParagraphImages':3,'rc17Legacy':0,'rc17Unlocated':0,'rc17Conflicts':0},
      }
    ]);
    expect(find.text('核验已保存文件'),findsOneWidget);
    await tester.ensureVisible(find.text('收录与文件详情'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('收录与文件详情'));
    await tester.pumpAndSettle();
    expect(find.textContaining('仅评分 1 · 段评 3'),findsOneWidget);
    expect(find.textContaining('书评图 1 · 段评图 3'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });

  for (final size in const [Size(320, 650), Size(844, 390), Size(1024, 768)]) {
    testWidgets('history separates pending and written totals at $size', (tester) async {
      await pumpCenter(tester, size, () async => [
        for (final pending in [true, false]) {
          'recordId': 'task-$pending', 'source': 'qimao', 'format': 'epub',
          'title': '足够长的原创测试书名用于验证大字号和窄屏的可读性',
          'status': pending ? '待确认文件' : '部分完成', 'outputCommitVersion': 2,
          if (!pending) 'existingPath': '/example.epub',
          'metrics': {'writtenBook': 2, 'writtenParagraph': 3, 'bookReceived': 6,
            'bookCollected': 4, 'writtenParagraphImages': 1, 'bookCompletion': 'target'},
        },
      ]);
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(find.text('核验已保存文件'), 160,
        scrollable: find.byType(Scrollable).first);
      expect(find.text('核验已保存文件'), findsOneWidget);
      await tester.ensureVisible(find.text('收录与文件详情'));
      await tester.pumpAndSettle();
      expect(find.text('实际写入：书评 2 · 段评 3'), findsOneWidget);
      expect(find.text('继续采集评论'), findsOneWidget);
      expect(find.textContaining('本轮响应'), findsNothing);
      await tester.tap(find.text('收录与文件详情'));
      await tester.pumpAndSettle();
      expect(find.text('本轮响应 6 条 · 接受 4 条书评'), findsOneWidget);
      expect(find.text('实写段评图片 1 张'), findsOneWidget);
      expect(find.text('达到本次上限，未核实全量'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('legacy Fanqie history explains missing IDs without manual imports or Qimao requests at large text', (tester) async {
    await pumpCenter(tester,const Size(320,650),() async => [{
      'recordId':'task-fanqie','source':'fanqie','format':'epub','title':'原创测试',
      'reviewFinalized':true,'status':'部分完成','existingPath':'/book.epub',
      'metrics':{'preservedReviewImages':2,'preservedChapterImages':1}
    }]);
    await tester.scrollUntilVisible(find.text('为何无法自动补评？'),150,
      scrollable:find.byType(Scrollable).first);
    expect(find.text('继续采集评论'),findsNothing);
    expect(find.text('从授权资料补评'),findsNothing);
    expect(find.text('自动补评并另存'),findsNothing);
    await tester.ensureVisible(find.text('为何无法自动补评？'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('为何无法自动补评？'));
    await tester.pumpAndSettle();
    expect(find.textContaining('旧历史没有章节编号'),findsOneWidget);
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('收录与文件详情'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('收录与文件详情'));
    await tester.pumpAndSettle();
    expect(find.textContaining('评论配图 2 张 · 正文插图 1 张'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });

  testWidgets('history retries errors without exposing exceptions and pages large lists', (tester) async {
    var attempts = 0;
    await pumpCenter(tester, const Size(768, 1024), () async {
      if (++attempts == 1) throw StateError('private');
      return [for (var i = 1; i <= 21; i++) {'title': '记录$i', 'recordId': 'task-$i'}];
    });
    expect(find.textContaining('private'), findsNothing);
    await tester.ensureVisible(find.text('读取历史失败，点击重试'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('读取历史失败，点击重试'));
    await tester.pumpAndSettle();
    expect(find.text('记录20'), findsOneWidget);
    expect(find.text('记录21'), findsNothing);
    await tester.ensureVisible(find.textContaining('显示更多记录'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('显示更多记录'));
    await tester.pumpAndSettle();
    expect(find.text('记录21'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
