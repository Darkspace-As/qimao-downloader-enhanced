import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/ui/screens/fanqie_novel_screen.dart';
import 'package:swiftcat_downloader/ui/widgets/publication_activity.dart';

void main() {
  for (final size in const [Size(320, 640), Size(844, 390), Size(1194, 834)]) {
    testWidgets(
      'publication phases and Fanqie controls stay readable at $size',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        Widget page(Widget child) => MaterialApp(
          theme: size.width > 600 ? ThemeData.dark() : ThemeData.light(),
          home: MediaQuery(
            data: MediaQueryData(
              size: size,
              textScaler: TextScaler.linear(size.width > 900 ? 1 : 1.9),
              padding: size.width > size.height
                  ? const EdgeInsets.symmetric(horizontal: 44)
                  : EdgeInsets.zero,
            ),
            child: Scaffold(body: SafeArea(child: child)),
          ),
        );
        const status = '正在写入 EPUB，已压缩 4000 章';
        await tester.pumpWidget(page(const PublicationActivity(status)));
        expect(find.bySemanticsLabel(status), findsOneWidget);
        expect(
          tester
              .widget<LinearProgressIndicator>(
                find.byType(LinearProgressIndicator),
              )
              .value,
          isNull,
        );
        expect(find.textContaining('%'), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(
          page(const PublicationActivity('正在下载', progress: .4)),
        );
        expect(find.text('正在下载 · 40%'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(page(const FanqieNovelScreen()));
        await tester.pumpAndSettle();
        final search = find.byTooltip('在线搜索');
        await tester.ensureVisible(search);
        await tester.pumpAndSettle();
        await tester.tap(search);
        await tester.pumpAndSettle();
        expect(find.text('请输入书名或 ID'), findsOneWidget);
        expect(find.byKey(const ValueKey('fanqie-batch-box')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
