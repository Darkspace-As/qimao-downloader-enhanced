import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/ui/widgets/book_actions.dart';

void main() {
  testWidgets(
    'native action results are scoped, validated and cancellation never falls through',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      const channel = MethodChannel('maofan/prompts');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      addTearDown(() {
        debugDefaultTargetPlatformOverride = null;
        messenger.setMockMethodCallHandler(channel, null);
      });
      await tester.pumpWidget(const MaterialApp(home: Scaffold()));
      final context = tester.element(find.byType(Scaffold));
      for (final reply in [null, '-1', '0', '01', '1', '2', 'busy']) {
        final options = [
          const BookAction('protected-id', '恢复时需要', 'lock', enabled: false),
          const BookAction('local-secret', '清理', 'trash', destructive: true),
        ];
        Object? sent;
        messenger.setMockMethodCallHandler(channel, (call) async {
          sent = call.arguments;
          options.clear();
          if (reply == 'busy') throw PlatformException(code: 'busy');
          return reply == null ? null : [reply];
        });
        final result = await chooseBookAction(context, '快照', options);
        await tester.pump();
        expect(sent.toString(), isNot(contains('local-secret')));
        expect(sent.toString(), isNot(contains('protected-id')));
        expect(sent.toString(), contains('style: actions'));
        expect(result, reply == '1' ? 'local-secret' : null);
        expect(find.byType(AlertDialog), findsNothing);
      }
      debugDefaultTargetPlatformOverride = null;
    },
  );
  testWidgets(
    'fallback supports a narrow surface, long labels, disabled rows and scrolling',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(350, 540));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.8)),
            child: const Scaffold(),
          ),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(1.8)),
            child: child!,
          ),
        ),
      );
      final context = tester.element(find.byType(Scaffold));
      final result = chooseBookAction(context, '章节书签', [
        const BookAction(-1, '已保护', 'lock', enabled: false),
        for (var i = 0; i < 16; i++)
          BookAction(i, '第$i章 · 那条通往河畔的路', 'bookmark'),
      ]);
      await tester.pumpAndSettle();
      await tester.tap(find.text('已保护'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      final last = find.text('第15章 · 那条通往河畔的路');
      await tester.scrollUntilVisible(
        last,
        160,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      await tester.tap(last);
      await tester.pumpAndSettle();
      expect(await result, 15);
      expect(tester.takeException(), isNull);
    },
  );
}
