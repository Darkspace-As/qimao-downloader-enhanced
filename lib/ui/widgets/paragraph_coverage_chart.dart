import 'package:flutter/material.dart';
import '../../enhanced/download/paragraph_coverage.dart';

/// Content-free visualization of observations. No network or file side effects.
class ParagraphCoverageChart extends StatelessWidget {
  const ParagraphCoverageChart({super.key, required this.coverage, this.compact = false});
  final ParagraphCoverage coverage;
  final bool compact;

  Color _color(ColorScheme scheme, String state) => switch (state) {
    'C' => scheme.primary,
    'N' => scheme.tertiary,
    'P' => scheme.secondary,
    'A' => scheme.brightness == Brightness.dark
        ? const Color(0xFFFFB95C) : const Color(0xFFA65C13),
    'E' => scheme.error,
    _ => scheme.outlineVariant,
  };

  Widget _bar(ColorScheme scheme, Map<String, int> counts, {double height = 10}) =>
      ClipRRect(borderRadius: BorderRadius.circular(4), child: SizedBox(
        height: height,
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final entry in counts.entries)
            if (entry.value > 0)
              Expanded(flex: entry.value, child: ColoredBox(color: _color(scheme, entry.key))),
        ]),
      ));

  String _description(Map<String, int> counts) => [
    for (final entry in counts.entries)
      if (entry.value > 0) '${ParagraphCoverage.labels[entry.key]} ${entry.value} 章',
  ].join('；');

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final counts = coverage.counts;
    final total = coverage.states.length;
    final reached = counts['C']! + counts['N']!;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('达到目标或无段评：$reached / $total 章', style: text.bodyMedium),
      const SizedBox(height: 6),
      Semantics(label: _description(counts), child: ExcludeSemantics(child: _bar(scheme, counts))),
      if (!compact) ...[
        const SizedBox(height: 8),
        for (final entry in counts.entries)
          Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Row(children: [
            Container(width: 10, height: 10,
              decoration: BoxDecoration(color: _color(scheme, entry.key), borderRadius: BorderRadius.circular(3))),
            const SizedBox(width: 8),
            Expanded(child: Text(ParagraphCoverage.labels[entry.key]!, style: text.bodySmall)),
            Text('${entry.value} 章', style: text.bodySmall),
          ])),
        const SizedBox(height: 12),
        Text('章节顺序分布', style: text.labelLarge),
        const SizedBox(height: 4),
        Text('每格为连续章节范围；混合状态按比例显示。', style: text.bodySmall),
        const SizedBox(height: 8),
        LayoutBuilder(builder: (context, constraints) {
          final columns = (constraints.maxWidth / 30).floor().clamp(3, 12).toInt();
          final width = ((constraints.maxWidth - (columns - 1) * 4) / columns).clamp(0.0, double.infinity).toDouble();
          return Wrap(spacing: 4, runSpacing: 4, children: [
            for (final bucket in coverage.buckets())
              SizedBox(width: width, child: Tooltip(
                message: '第 ${bucket.first}–${bucket.last} 章：${_description(bucket.counts)}',
                child: Semantics(
                  label: '第 ${bucket.first} 至 ${bucket.last} 章：${_description(bucket.counts)}',
                  child: ExcludeSemantics(child: _bar(scheme, bucket.counts, height: 16)),
                ),
              )),
          ]);
        }),
        const SizedBox(height: 8),
        Text('仅表示本次设置目标及已观察的来源状态，不代表全书评论总量或 EPUB 实际写入数。',
          style: text.bodySmall),
      ],
    ]);
  }
}
