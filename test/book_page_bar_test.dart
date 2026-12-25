import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/ui/widgets/book_page_bar.dart';

void main() {
  const ios = TargetPlatformVariant({TargetPlatform.iOS});
  const capability = MethodChannel('maofan/glass');
  const codec = StandardMethodCodec();
  testWidgets(
    'pushed pages use native commands, respect disabled actions and pop once',
    (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(capability, (_) async => true);
      int? id;
      messenger.setMockMethodCallHandler(SystemChannels.platform_views, (
        call,
      ) async {
        if (call.method == 'create') {
          final data = call.arguments as Map;
          expect(data['viewType'], 'maofan/book-bar');
          id = data['id'];
        }
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(capability, null);
        messenger.setMockMethodCallHandler(SystemChannels.platform_views, null);
      });
      var calls = 0;
      final key = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: key,
          home: const Scaffold(body: Text('主页')),
        ),
      );
      key.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            appBar: BookPageBar(
              '书库',
              actions: [
                const IconButton(
                  tooltip: '文件',
                  onPressed: null,
                  icon: Icon(Icons.folder),
                ),
                TextButton(onPressed: () => calls++, child: const Text('刷新')),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final view = tester.widget<UiKitView>(find.byType(UiKitView));
      final config = view.creationParams as Map;
      expect(config['title'], '书库');
      expect(config['page'], {
        'back': true,
        'commands': [
          {'title': '文件', 'enabled': false},
          {'title': '刷新', 'enabled': true},
        ],
      });
      expect(id, isNotNull);
      Future<void> send(String value) async {
        await messenger.handlePlatformMessage(
          'maofan/book-bar/$id',
          codec.encodeMethodCall(MethodCall('action', value)),
          (_) {},
        );
        await tester.pumpAndSettle();
      }

      for (final value in ['0', '-1', '9', 'epub', '1']) {
        await send(value);
      }
      expect(calls, 1);
      await send('back');
      expect(find.text('主页'), findsOneWidget);
      await send('1');
      expect(calls, 1);
    },
    variant: ios,
  );

  testWidgets(
    'unavailable native host and accessibility modes keep toolbar actions',
    (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      addTearDown(() => messenger.setMockMethodCallHandler(capability, null));
      int count = 0;
      for (final mode in ['missing', 'large', 'contrast', 'bold', 'split']) {
        messenger.setMockMethodCallHandler(
          capability,
          (_) async => mode != 'missing',
        );
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(
                size: const Size(390, 800),
                textScaler: TextScaler.linear(mode == 'large' ? 2 : 1),
                boldText: mode == 'bold',
                highContrast: mode == 'contrast',
              ),
              child: Align(
                child: SizedBox(
                  width: mode == 'split' ? 300 : 390,
                  child: Scaffold(
                    appBar: BookPageBar(
                      '任务管理',
                      key: ValueKey(mode),
                      actions: [
                        IconButton(
                          tooltip: '刷新',
                          onPressed: () => count++,
                          icon: const Icon(Icons.refresh),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(UiKitView), findsNothing);
        await tester.tap(find.byTooltip('刷新'));
      }
      expect(count, 5);
    },
    variant: ios,
  );
}
