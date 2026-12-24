import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/ui/widgets/native_glass_navigation.dart';

void main() {
  testWidgets('supported iOS keeps accessible Flutter navigation at high contrast or large text', (tester) async {
    const channel = MethodChannel('maofan/glass');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var probes = 0;
    messenger.setMockMethodCallHandler(channel, (call) async { probes++; return true; });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    for (final highContrast in [false, true]) {
      await tester.pumpWidget(MaterialApp(home: MediaQuery(
        data: MediaQueryData(size: const Size(390, 844), highContrast: highContrast,
          textScaler: TextScaler.linear(highContrast ? 1 : 2)),
        child: NativeGlassNavigation(selectedIndex: 0, onSelected: (_) {},
          fallback: const Text('可访问导航')))));
      await tester.pumpAndSettle();
      expect(find.text('可访问导航'), findsOneWidget);
      expect(find.byType(UiKitView), findsNothing);
    }
    expect(probes, greaterThan(0));
  }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));

  testWidgets('inset split view and bold text avoid a cramped native bar', (tester) async {
    const channel = MethodChannel('maofan/glass');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async => true);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    for (final data in const [
      MediaQueryData(size: Size(380, 320), padding: EdgeInsets.symmetric(horizontal: 44)),
      MediaQueryData(size: Size(430, 932), boldText: true),
      MediaQueryData(size: Size(320, 800), textScaler: TextScaler.linear(1.5)),
      MediaQueryData(size: Size(390, 844), padding: EdgeInsets.symmetric(horizontal: 30),
        textScaler: TextScaler.linear(1.45)),
    ]) {
      await tester.pumpWidget(MaterialApp(home: MediaQuery(data: data,
        child: NativeGlassNavigation(selectedIndex: 0, onSelected: (_) {},
          fallback: const Text('自适应导航')))));
      await tester.pumpAndSettle();
      expect(find.text('自适应导航'), findsOneWidget);
      expect(find.byType(UiKitView), findsNothing);
    }
  }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));

  testWidgets('native surface uses its pane constraints inside a large iPad window', (tester) async {
    const channel=MethodChannel('maofan/glass');
    final messenger=TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel,(call)async=>true);
    addTearDown(()=>messenger.setMockMethodCallHandler(channel,null));
    var selected=0;
    for(final size in [const Size(290,100),const Size(500,68)]) {
      await tester.pumpWidget(MaterialApp(home:MediaQuery(
        data:const MediaQueryData(size:Size(1024,768)),
        child:Center(child:SizedBox.fromSize(size:size,child:NativeGlassNavigation(
          selectedIndex:0,onSelected:(_){},fallback:TextButton(
            onPressed:()=>selected++,child:const Text('分屏导航'))))))));
      await tester.pumpAndSettle();
      expect(find.byType(UiKitView),findsNothing);
      await tester.tap(find.text('分屏导航'));
    }
    expect(selected,2);
  }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));

  testWidgets('missing or unsupported native capability retains working Flutter navigation', (tester) async {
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
  }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));
}
