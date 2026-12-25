import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/ui/widgets/appearance_controls.dart';
import 'package:swiftcat_downloader/ui/widgets/review_task_budget_dialog.dart';
import 'package:swiftcat_downloader/ui/widgets/download_epub_dialog.dart';
import 'package:swiftcat_downloader/enhanced/download/download_epub.dart';

void main() {
  for (final size in [
    const Size(320, 640),
    const Size(740, 360),
    const Size(1024, 768),
  ]) {
    for (final key in ['budget', 'color', 'layout']) {
      testWidgets('$key fallback $size', (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData.dark(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(size.width == 320 ? 1.8 : 1.1),
              ),
              child: child!,
            ),
            home: const Scaffold(),
          ),
        );
        final context = tester.element(find.byType(Scaffold));
        final future = switch (key) {
          'budget' => chooseReviewTaskBudget(
            context,
            initial: 500,
            title: '确认全书补评采集额度',
          ),
          'color' => pickBookColor(context, const Color(0xff123456)),
          _ => showDownloadEpubOptions(
            context,
            const DownloadEpubOptions(layout: DownloadEpubLayout.custom),
            sourceAvailable: false,
            settingsOnly: true,
            section: 'layout',
          ),
        };
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        if (key == 'budget') {
          final choice = find.byKey(const ValueKey('review-budget-1000'));
          await tester.ensureVisible(choice);
          await tester.pumpAndSettle();
          expect(choice.hitTestable(), findsOneWidget);
          await tester.tap(choice);
          await tester.pumpAndSettle();
          final confirm = find.byKey(const ValueKey('confirm-review-budget'));
          expect(confirm.hitTestable(), findsOneWidget);
          await tester.tap(confirm);
          await tester.pumpAndSettle();
          expect(await future, 1000);
          return;
        }
        Navigator.of(context).pop();
        await tester.pumpAndSettle();
        expect(await future, isNull);
      });
    }
  }
}
