// SSLA v1.0 or later; non-commercial. Updated 2026-12-01.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/main.dart';
import 'package:swiftcat_downloader/providers/theme_provider.dart';
import 'package:swiftcat_downloader/providers/book_provider.dart';

void main() {
  test('RC24 metrics observer is throttled but internal totals and terminal values remain exact',(){
    final shown=<Map<String,Object?>>[];
    final buffer=DownloadMetricsBuffer(shown.add);
    buffer.reset({'requests':0});
    for(var i=1;i<=100;i++){buffer.publish({'reviewPhase':'collecting','requests':i});}
    expect(buffer.read()['requests'],100);
    expect(shown.length,lessThan(100));
    buffer.publish({'reviewPhase':'finished','requests':100});
    expect(shown.last['requests'],100);
    expect(shown.last['reviewPhase'],'finished');
  });
  test('RC22 custom color and grayscale presets remain distinct', () {
    final mono=appTheme(AppPalette.monochrome,Brightness.light).colorScheme;
    final graphite=appTheme(AppPalette.graphite,Brightness.light).colorScheme;
    final silver=appTheme(AppPalette.silver,Brightness.light).colorScheme;
    expect(graphite, isNot(mono));
    expect(silver, isNot(graphite));
    final red=appTheme(AppPalette.custom,Brightness.light,customColor:const Color(0xFFCC5533)).colorScheme;
    final blue=appTheme(AppPalette.custom,Brightness.light,customColor:const Color(0xFF3355CC)).colorScheme;
    expect(red.primary,isNot(blue.primary));
  });
  testWidgets('Home exposes offline tools without network requests', (tester) async {
    await tester.pumpWidget(ProviderScope(overrides: [downloadHistoryLoaderProvider.overrideWithValue(() async => [])], child: const MyApp()));
    await tester.pumpAndSettle();

    expect(find.text('猫番'), findsOneWidget);
    expect(find.byTooltip('高级离线导出'), findsNothing);
    expect(find.byTooltip('独立评论工具'), findsNothing);
    expect(find.byType(TextField), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Search draft survives a theme change', (tester) async {
    final container = ProviderContainer(overrides: [downloadHistoryLoaderProvider.overrideWithValue(() async => [])]);
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const MyApp()),
    );
    await tester.pumpAndSettle();

    final field = find.byType(TextField);
    await tester.enterText(field, 'local sample');
    container.read(themeProvider.notifier).toggleTheme(Brightness.light);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).controller?.text, 'local sample');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Empty search shows validation rather than a request', (tester) async {
    await tester.pumpWidget(ProviderScope(overrides: [downloadHistoryLoaderProvider.overrideWithValue(() async => [])], child: const MyApp()));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('开始搜索'));
    await tester.pump();
    expect(find.text('请输入小说ID、链接或关键词'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('compact landscape switches to rail and preserves the search draft on rotation', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(740,360);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(overrides:[
      downloadHistoryLoaderProvider.overrideWithValue(() async => []),
    ],child:const MyApp()));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationRail), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('qimao-search-box')), '旋转后仍保留');
    tester.view.physicalSize = const Size(360,740);
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.text('旋转后仍保留'), findsOneWidget);
    expect(tester.takeException(),isNull);
  });

  for (final width in [390.0, 1024.0]) {
    testWidgets('Adaptive navigation and palette preserve draft at width $width', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 844);
      addTearDown(tester.view.reset);
      final container = ProviderContainer(overrides: [downloadHistoryLoaderProvider.overrideWithValue(() async => [])]);
      addTearDown(container.dispose);
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container, child: const MyApp(),
      ));
      await tester.pumpAndSettle();
      expect(find.byType(width >= 800 ? NavigationRail : NavigationBar), findsOneWidget);
      final searchBox = find.byKey(const ValueKey('qimao-search-box'));
      final batchBox = find.byKey(const ValueKey('qimao-batch-box'));
      expect(tester.getSize(searchBox).width, closeTo(tester.getSize(batchBox).width, 0.01));
      expect(tester.getSize(searchBox).height, closeTo(tester.getSize(batchBox).height, 1));
      await tester.enterText(find.byType(TextField), 'my local sample');
      expect(find.text('工作台'), findsNothing);
      if (width >= 800) {
        expect(tester.widget<NavigationRail>(find.byType(NavigationRail)).destinations.length, 4);
      } else {
        expect(tester.widget<NavigationBar>(find.byType(NavigationBar)).destinations.length, 4);
      }
      await tester.tap(find.text('番茄'));
      await tester.pumpAndSettle();
      expect(find.text('番茄小说'), findsOneWidget);
      expect(find.text('在线搜索番茄小说（书名或 ID）'), findsOneWidget);
      expect(find.byKey(const ValueKey('fanqie-batch-box')),findsOneWidget);
      expect(find.text('请输入小说ID以获取信息'),findsOneWidget);
      expect(find.text('输入书名开始实时搜索'), findsNothing);
      expect(find.text('实时在线搜索、章节目录及小说下载'), findsNothing);
      expect(find.text('连接番茄只读服务'), findsNothing);
      expect(find.text('导入番茄小说资料'), findsNothing);
      expect(find.text('导入已下载的 TXT'), findsNothing);
      expect(find.text('保存已下载的 EPUB'), findsNothing);
      expect(find.text('追加同书书评 JSON'), findsNothing);
      expect(find.text('漫画'), findsNothing);
      expect(find.text('短剧'), findsNothing);
      await tester.tap(find.text('设置').first);
      await tester.pumpAndSettle();
      for(final removed in ['独立评论工具','评论临时处理区','准备就绪']){
        expect(find.text(removed),findsNothing);
      }
      for (final label in ['主题显示', '高级离线导出', '账号管理', '我的书库', '使用指南']) {
        expect(find.text(label), findsOneWidget);
      }
      expect(find.text('任务管理'), findsNothing);
      await tester.tap(find.text('书籍设置').first);
      await tester.pumpAndSettle();
      expect(find.text('任务管理'), findsOneWidget);
      await tester.tap(find.text('任务管理'));
      await tester.pumpAndSettle();
      expect(find.text('当前任务'), findsOneWidget);
      expect(find.byType(BackButton), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      final group = find.byKey(const ValueKey('book-settings-group'));
      expect(group, findsOneWidget);
      expect(find.descendant(of: group, matching: find.byType(ListTile)), findsNWidgets(6));
      expect(find.descendant(of: group, matching: find.byType(Divider)), findsNWidgets(5));
      expect(find.text('扉页与书籍资料'), findsOneWidget);
      await tester.tap(find.text('设置').first);
      await tester.pumpAndSettle();
      expect(find.text('淡粉'), findsNothing);
      await tester.ensureVisible(find.text('主题显示'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('主题显示'));
      await tester.pumpAndSettle();
      final rose = find.widgetWithText(ChoiceChip, '淡粉');
      await tester.ensureVisible(rose);
      await tester.pumpAndSettle();
      await tester.tap(rose);
      await tester.pumpAndSettle();
      expect(container.read(paletteProvider), AppPalette.rose);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('诊断日志'), findsNothing);
      await tester.ensureVisible(find.text('使用指南'));
      await tester.tap(find.text('使用指南'));
      await tester.pumpAndSettle();
      expect(find.text('关于猫番'),findsOneWidget);
      await tester.ensureVisible(find.text('工具与诊断'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('工具与诊断'));
      await tester.pumpAndSettle();
      expect(find.text('诊断日志'), findsOneWidget);
      expect(find.text('清除评论采集缓存'), findsOneWidget);
      expect(find.text('清除 EPUB 补评快照'), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text('七猫'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(find.byType(TextField)).controller?.text, 'my local sample');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
