import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/ui/widgets/native_glass_navigation.dart';

void main() {
  testWidgets('missing or unsupported native capability retains working Flutter navigation', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    const channel = MethodChannel('maofan/glass');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async => false);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    var selected = -1;
    await tester.pumpWidget(MaterialApp(home: Scaffold(bottomNavigationBar:
      NativeGlassNavigation(selectedIndex: 0, onSelected: (i) => selected = i,
        fallback: NavigationBar(selectedIndex: 0, onDestinationSelected: (i) => selected = i,
          destinations: const [
            NavigationDestination(icon: Icon(Icons.book), label: '七猫'),
            NavigationDestination(icon: Icon(Icons.book_outlined), label: '番茄'),
          ])))));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(UiKitView), findsNothing);
    await tester.tap(find.text('番茄'));
    expect(selected, 1);
  });
}
