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
        for (final (status, fraction) in const [
          ('正在写入 EPUB，已压缩 1000/4000 章', .25),
          ('正在整理配图，已暂存 400/800 张', .5),
          ('正在增量合并，已处理 4000/4000 章', 1.0),
          ('正在增量合并，已处理 8/0 章', null),
          ('正在增量合并，已处理 章', null),
          ('正在核验 EPUB 内容与评论', null),
          ('正在核验 EPUB，已检查 3020/4000 章', .755),
          ('正在核验 EPUB，已检查 4000/4000 章', 1.0),
          ('正在核验 EPUB，已检查 100/10 章', null),
          ('正在核验目录、配图与收录数量', null),
        ]) {
          await tester.pumpWidget(
            page(PublicationActivity(status, progress: .65)),
          );
          if (status == '正在核验 EPUB，已检查 4000/4000 章') {
            expect(
              find.bySemanticsLabel('$status，章节已检查，仍需核验资源并保存文件'),
              findsOneWidget,
            );
            expect(
              find.byIcon(Icons.fact_check_outlined),
              size.width > 900 ? findsOneWidget : findsNothing,
            );
          }
          expect(
            tester
                .widget<LinearProgressIndicator>(
                  find.byType(LinearProgressIndicator),
                )
                .value,
            fraction,
          );
          expect(find.textContaining('%'), findsNothing);
          expect(
            find.textContaining('仍需核验'),
            fraction == 1 ? findsOneWidget : findsNothing,
          );
          expect(tester.takeException(), isNull);
        }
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
