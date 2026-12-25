import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/enhanced/download/download_epub.dart';
import 'package:swiftcat_downloader/enhanced/epub3_exporter.dart';
import 'package:swiftcat_downloader/ui/widgets/download_epub_dialog.dart';
import 'package:swiftcat_downloader/ui/widgets/review_task_budget_dialog.dart';
import 'package:swiftcat_downloader/ui/widgets/appearance_controls.dart';
import 'package:swiftcat_downloader/ui/screens/epub_configuration_editor.dart';

void main() {
  const config = EpubConfiguration(
    marginTop: 1,
    marginRight: 2,
    marginBottom: 3,
    marginLeft: 4,
    titleTemplate: '第{index}章 {title}',
    showUpdated: false,
    showDescription: false,
    showIllustrations: false,
    showVolumeTitle: false,
    pageBreakBeforeChapter: false,
    showCopyright: false,
  );
  testWidgets(
    'saving another section preserves all four margins, flags and actual EPUB headings',
    (tester) async {
      await tester.pumpWidget(const MaterialApp(home: Scaffold()));
      final future = showDownloadEpubOptions(
        tester.element(find.byType(Scaffold)),
        const DownloadEpubOptions(
          layout: DownloadEpubLayout.custom,
          customTypography: config,
        ),
        sourceAvailable: false,
        settingsOnly: true,
        section: 'title',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存默认设置'));
      await tester.pumpAndSettle();
      final result = DownloadEpubOptions.fromJson((await future)!.toJson());
      expect(result.typography.toJson(), config.toJson());
      final zip = ZipDecoder().decodeBytes(
        Epub3Exporter().export(
          EpubBook(
            identifier: 'sample',
            title: '书',
            author: '作者',
            chapters: [const EpubChapter(id: 'a', title: '开篇', content: '正文')],
          ),
          configuration: result.typography,
        ),
        verify: true,
      );
      String text(String path) =>
          utf8.decode(zip.findFile('EPUB/$path')!.content);
      expect(text('styles/book.css'), contains('margin: 1.0% 2.0% 3.0% 4.0%'));
      expect(text('text/chapter-1.xhtml'), contains('第1章 开篇'));
    },
  );
  testWidgets(
    'iOS editor validates returned numbers, choices, flags and RGB before applying',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      const channel = MethodChannel('maofan/prompts');
      final messenger = tester.binding.defaultBinaryMessenger;
      try {
        await tester.pumpWidget(const MaterialApp(home: Scaffold()));
        final context = tester.element(find.byType(Scaffold));
        final changes = <String, String>{};
        var cancel = false;
        messenger.setMockMethodCallHandler(channel, (call) async {
          expect(call.method, 'present');
          if (cancel) return null;
          final fields = (call.arguments['fields'] as List).cast<Map>();
          return [
            for (final f in fields) changes[f['label']] ?? f['value'] as String,
          ];
        });
        Future<EpubConfiguration?> edit() => editBookTypography(
          context,
          config,
          unsupported: () => fail('unexpected fallback'),
        );
        expect((await edit())!.toJson(), config.toJson());
        changes['正文对齐'] = 'justify';
        changes['上边距 %'] = '6.5';
        expect((await edit())!.alignment, 'justify');
        expect((await edit())!.marginTop, 6.5);
        for (final value in ['NaN', '41', 'Infinity', '-1']) {
          changes['上边距 %'] = value;
          expect(await edit(), isNull);
        }
        changes.clear();
        changes['章节前分页'] = 'invalid';
        expect(await edit(), isNull);
        changes['本次采集额度'] = '200';
        expect(
          await chooseReviewTaskBudget(context, initial: 0, title: '额度'),
          isNull,
        );
        changes['本次采集额度'] = '500';
        expect(
          await chooseReviewTaskBudget(context, initial: 0, title: '额度'),
          500,
        );
        changes['颜色'] = '#123456';
        expect(
          await pickBookColor(context, Colors.red),
          const Color(0xff123456),
        );
        changes['颜色'] = '#FFFF';
        expect(await pickBookColor(context, Colors.red), isNull);
        cancel = true;
        expect(await edit(), isNull);
        expect(find.byType(AlertDialog), findsNothing);
      } finally {
        messenger.setMockMethodCallHandler(channel, null);
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );
}
