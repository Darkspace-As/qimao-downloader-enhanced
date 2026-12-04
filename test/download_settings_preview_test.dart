import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/enhanced/download/download_epub.dart';
import 'package:swiftcat_downloader/ui/widgets/download_epub_dialog.dart';
import 'package:swiftcat_downloader/ui/widgets/review_task_budget_dialog.dart';

void main() {
  testWidgets('RC21 task budget is explicit even for old defaults and preserves authorization', (tester) async {
    DownloadEpubOptions? result;
    const options=DownloadEpubOptions(authorizedOnlineReviews:true,continuousRequests:0,paragraphReviewLimit:5);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder:(context)=>
      TextButton(onPressed:() async {
        final budget=await chooseReviewTaskBudget(context,initial:options.continuousRequests,title:'确认全书补评采集额度');
        if(budget!=null){result=options.withContinuousBudget(budget);}
      },child:const Text('open'))))));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('单轮 1000 次'),findsOneWidget);
    expect(find.textContaining('30分钟'),findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('review-budget-1000')));
    await tester.pumpAndSettle();
    expect(find.textContaining('共 1000 次'),findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('confirm-review-budget')));
    await tester.pumpAndSettle();
    expect(result?.continuousRequests,1000);
    expect(result?.authorizedOnlineReviews,isTrue);
    expect(result?.paragraphReviewLimit,5);
    expect(DownloadEpubOptions.fromJson(result!.toJson()).continuousRequests,1000);
  });

  testWidgets('layout presets immediately change the visible preview and returned configuration', (tester) async {
    DownloadEpubOptions? result;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) =>
      TextButton(onPressed: () async {
        result = await showDownloadEpubOptions(context, const DownloadEpubOptions(),
          sourceAvailable: false, settingsOnly: true, section: 'layout');
      }, child: const Text('open'))))));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('实时预览 · 16 px / 行高 1.8'), findsOneWidget);
    await tester.tap(find.text('紧凑'));
    await tester.pumpAndSettle();
    expect(find.text('实时预览 · 15 px / 行高 1.5'), findsOneWidget);
    await tester.tap(find.text('宽松'));
    await tester.pumpAndSettle();
    expect(find.text('实时预览 · 18 px / 行高 2.0'), findsOneWidget);
    await tester.tap(find.text('保存默认设置'));
    await tester.pumpAndSettle();
    expect(result?.layout, DownloadEpubLayout.loose);
    expect(result?.typography.fontSize, 18);
  });

  testWidgets('title layout font preset updates preview, survives apply and saves', (tester) async {
    DownloadEpubOptions? result;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) =>
      TextButton(onPressed: () async {
        result = await showDownloadEpubOptions(context, const DownloadEpubOptions(),
          sourceAvailable: false, settingsOnly: true, section: 'title');
      }, child: const Text('open'))))));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('扉页文字与布局'), 300,
      scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('扉页文字与布局'));
    await tester.pumpAndSettle();
    expect(find.text('标准'), findsOneWidget);
    await tester.tap(find.text('大'));
    await tester.pumpAndSettle();
    final preset = const TitlePageLayout().withFontPreset(1.15);
    final footer = tester.widget<Text>(find.text('来源：七猫小说 · 个人电子书导出'));
    expect(footer.style?.fontSize, preset['footerSize']);
    await tester.tap(find.text('应用扉页布局'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存默认设置'));
    await tester.pumpAndSettle();
    expect(result?.titlePage.layout['footerSize'], preset['footerSize']);
    expect(result?.titlePage.layout['messageSize'], preset['messageSize']);
  });
}
