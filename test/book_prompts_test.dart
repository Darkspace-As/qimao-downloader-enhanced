import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/ui/widgets/book_prompts.dart';

void main() {
  const channel = MethodChannel('maofan/prompts');
  const fields = [
    BookField('起始章节（序号）', value: '1', number: true),
    BookField('结束章节（序号）', value: '100', number: true),
  ];
  Future<BuildContext> mount(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: const Scaffold(body: SizedBox()),
      ),
    );
    return tester.element(find.byType(Scaffold));
  }

  testWidgets(
    'native destructive confirmation requires an explicit empty result',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final messenger = tester.binding.defaultBinaryMessenger;
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      try {
        final context = await mount(tester);
        Object? result;
        messenger.setMockMethodCallHandler(channel, (call) async {
          expect(call.method, 'present');
          expect(call.arguments['dark'], true);
          expect(call.arguments['destructive'], true);
          expect(call.arguments['confirm'], '清除');
          expect(call.arguments['fields'], isEmpty);
          return result;
        });
        expect(await confirmClearReviewCache(context), false);
        result = ['bad'];
        expect(await confirmClearReviewCache(context), false);
        result = [];
        expect(await confirmClearReviewCache(context), true);
        expect(find.byType(AlertDialog), findsNothing);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );
  testWidgets(
    'iOS results are validated and busy never launches another dialog',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final messenger = tester.binding.defaultBinaryMessenger;
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      try {
        final context = await mount(tester);
        Future<List<String>?> ask() =>
            showBookEditor(context, '章节范围', fields, rangeTotal: 121);
        for (final values in [
          ['0', '1'],
          ['1', '101'],
          ['100', '99'],
          ['22', '122'],
          [1, 2],
          ['1'],
          ['22', '121'],
        ]) {
          messenger.setMockMethodCallHandler(channel, (call) async {
            expect(call.arguments['rangeTotal'], 121);
            expect(call.arguments['fields'].first['number'], true);
            return values;
          });
          expect(await ask(), values.last == '121' ? values : null);
        }
        messenger.setMockMethodCallHandler(
          channel,
          (_) async => throw PlatformException(code: 'busy'),
        );
        expect(await ask(), null);
        expect(find.byType(AlertDialog), findsNothing);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );
  testWidgets(
    'fallback accepts a later 100 chapter range with large text on a narrow screen',
    (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final context = await mount(tester);
      final result = showBookEditor(context, '章节范围', fields, rangeTotal: 121);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).last, '121');
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(find.textContaining('最多 100 章'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField).first, '22');
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(await result, ['22', '121']);
      expect(tester.takeException(), isNull);
    },
  );
}
