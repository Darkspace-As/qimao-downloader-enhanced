import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/ui/screens/long_review_archive_screen.dart';

void main() {
  testWidgets(
    'comment workspace preserves the selected source across resize and large type',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      Future<void> resize(Size size, {bool dark = false}) async {
        tester.view.physicalSize = size;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              reviewWorkspaceBooksProvider.overrideWithValue(() async => []),
            ],
            child: MaterialApp(
              theme: dark ? ThemeData.dark() : ThemeData.light(),
              home: MediaQuery(
                data: MediaQueryData(
                  size: size,
                  textScaler: const TextScaler.linear(1.7),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                child: const LongReviewArchiveScreen(
                  initialBookId: '123',
                  initialSourcePath: '/local/这是一条很长的书籍文件名用来测试换行.epub',
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      await resize(const Size(320, 660));
      expect(find.byKey(const ValueKey('review-compact-view')), findsOneWidget);
      expect(find.text('七猫在线大容量补评'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, 'fanqie:123');
      await tester.pumpAndSettle();
      expect(find.text('七猫在线大容量补评'), findsNothing);
      expect(find.text('大容量 EPUB 增量合并'), findsOneWidget);
      await resize(const Size(1024, 768), dark: true);
      expect(find.byKey(const ValueKey('review-split-view')), findsOneWidget);
      expect(find.text('fanqie:123'), findsOneWidget);
      await tester.ensureVisible(find.text('导入、导出与清理'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('导入、导出与清理'));
      await tester.pumpAndSettle();
      expect(find.text('导入 JSONL'), findsOneWidget);
      expect(find.text('导出 SQLite'), findsOneWidget);
      await resize(const Size(844, 390));
      expect(find.byKey(const ValueKey('review-compact-view')), findsOneWidget);
      expect(find.text('fanqie:123'), findsOneWidget);
    },
  );
}
