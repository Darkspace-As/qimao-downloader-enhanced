import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/enhanced/download/download_epub.dart';
import 'package:swiftcat_downloader/ui/widgets/download_epub_dialog.dart';

void main() {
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
}
