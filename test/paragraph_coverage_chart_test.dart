import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/enhanced/download/paragraph_coverage.dart';
import 'package:swiftcat_downloader/ui/widgets/paragraph_coverage_chart.dart';

void main() {
  test('bounded ordered buckets account for all 10000 chapters and mixed states', () {
    final states = List.generate(10000, (i) => 'UEANPC'[i % 6]).join();
    final coverage = ParagraphCoverage.parse(states)!;
    final groups = coverage.buckets().toList();
    expect(groups.length, lessThanOrEqualTo(60));
    expect(groups.first.first, 1);
    expect(groups.last.last, 10000);
    expect(coverage.counts.values.fold<int>(0, (a, b) => a + b), 10000);
    for (final state in ParagraphCoverage.labels.keys) {
      expect(groups.fold<int>(0, (n, b) => n + b.counts[state]!), coverage.count(state));
    }
    for (var i = 1; i < groups.length; i++) {
      expect(groups[i].first, groups[i - 1].last + 1);
    }
    expect(groups.first.counts.values.where((v) => v > 0).length, 6);
    expect(() => coverage.buckets(maxBuckets: 0).toList(), throwsArgumentError);
  });

  testWidgets('full and compact summaries distinguish target and actual source status', (tester) async {
    final coverage = ParagraphCoverage.parse('UEANPC')!;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ListView(
      padding: const EdgeInsets.all(16), children: [
        ParagraphCoverageChart(coverage: coverage),
        ParagraphCoverageChart(coverage: coverage, compact: true),
      ],
    ))));
    expect(find.text('达到目标或无段评：2 / 6 章'), findsNWidgets(2));
    expect(find.text('章节顺序分布'), findsOneWidget);
    expect(find.text('尚未核验'), findsOneWidget);
    expect(find.text('已核验，尚未收录完整'), findsOneWidget);
    final colored = find.descendant(of: find.byType(ParagraphCoverageChart).first, matching: find.byType(ColoredBox));
    expect(colored, findsWidgets);
    expect(tester.getSize(colored.first).height, greaterThan(0));
    expect(tester.takeException(), isNull);
  });
}
