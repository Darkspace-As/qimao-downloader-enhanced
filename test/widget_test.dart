// SSLA v1.0 or later; non-commercial. Updated 2026-12-01.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/main.dart';
import 'package:swiftcat_downloader/providers/theme_provider.dart';

void main() {
  testWidgets('Home exposes offline tools without network requests', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: MyApp()));
    await tester.pumpAndSettle();

    expect(find.text('灵猫小说下载器'), findsOneWidget);
    expect(find.byTooltip('高级离线导出'), findsOneWidget);
    expect(find.byTooltip('独立评论工具'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Search draft survives a theme change', (tester) async {
    final container = ProviderContainer();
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
    await tester.pumpWidget(const ProviderScope(child: MyApp()));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.search).first);
    await tester.pump();
    expect(find.text('请输入小说ID、链接或关键词'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
