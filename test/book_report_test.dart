import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/enhanced/download/paragraph_coverage.dart';
import 'package:swiftcat_downloader/enhanced/reviews/review.dart';
import 'package:swiftcat_downloader/ui/widgets/book_report.dart';

void main() {
  testWidgets(
    'native report separates file receipts from history and excludes source identifiers',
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
      late Map sent;
      messenger.setMockMethodCallHandler(channel, (call) async {
        sent = call.arguments as Map;
        return null;
      });
      expect(
        await showCoverageReport(context, ParagraphCoverage.parse('CNUPEA')!, {
          'writtenParagraph': 14,
          'matchedSourceRows': 27,
          'matchedTargetRows': 19,
          'historicalParagraphCoverageV1': 'CNCNEA',
          'bookId': 'secret-id',
          'cursor': 'secret-cursor',
        }),
        isNull,
      );
      final fields = sent['fields'] as List;
      expect(fields.every((f) => f['style'] == 'report'), isTrue);
      expect(fields.first['actions'].first['detail'], '14 条');
      expect(fields[1]['actions'].first['fraction'], 1 / 6);
      expect(fields[1].toString(), contains('27 条'));
      expect(fields[1].toString(), contains('19 条'));
      expect(fields[1].toString(), contains('第 3–4 章'));
      expect(fields[3]['label'], '跨轮历史来源观察');
      expect(sent.toString(), isNot(contains('secret-')));
      await showReviewDetail(
        context,
        Review(type: ReviewType.book, id: 'secret-id', rating: 3),
      );
      expect(sent.toString(), contains('仅评分'));
      expect(sent.toString(), contains('来源评价等级：3'));
      expect(sent.toString(), isNot(contains('secret-id')));
      expect(find.byType(AlertDialog), findsNothing);
      debugDefaultTargetPlatformOverride = null;
    },
  );

  testWidgets(
    'coverage fallback remains readable and dismissible with large type',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 568));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(1.8)),
            child: child!,
          ),
          home: const Scaffold(),
        ),
      );
      final context = tester.element(find.byType(Scaffold));
      final pending = showCoverageReport(
        context,
        ParagraphCoverage.parse('UP' * 100)!,
        {'writtenParagraph': -1},
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('未知'), findsWidgets);
      await tester.drag(find.byType(ListView), const Offset(0, -570));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();
      expect(await pending, isNull);
    },
  );
}
