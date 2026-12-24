import 'package:flutter/material.dart';

/// A shared, content-free book-review summary. Source totals and collected
/// records are independent; neither represents audited EPUB output.
class BookReviewSummary extends StatelessWidget {
  const BookReviewSummary({super.key, required this.textCount, required this.ratingCount,
    required this.status, this.target, this.reportedTotal, this.pages, this.rejected,
    this.duplicates, this.knownLikes, this.knownTimes});
  final int textCount, ratingCount;
  final int? target, reportedTotal, pages, rejected, duplicates, knownLikes, knownTimes;
  final String status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final total = textCount + ratingCount;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('书评收录观察', style: theme.textTheme.titleMedium),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(child: _value(theme, '文字书评', textCount)),
        Expanded(child: _value(theme, '仅评分', ratingCount)),
        Expanded(child: _value(theme, '已取得', total)),
      ]),
      const SizedBox(height: 8),
      if (total > 0) Semantics(label: '文字书评 $textCount 条，仅评分 $ratingCount 条',
        child: ClipRRect(borderRadius: BorderRadius.circular(5), child: SizedBox(height: 8,
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (textCount > 0) Expanded(flex: textCount, child: ColoredBox(color: colors.primary)),
            if (ratingCount > 0) Expanded(flex: ratingCount, child: ColoredBox(color: colors.tertiary)),
          ]),
        ))),
      if (target != null) Padding(padding: const EdgeInsets.only(top: 8),
        child: LinearProgressIndicator(value: target! > 0 ? (total / target!).clamp(0.0, 1.0).toDouble() : 0)),
      const SizedBox(height: 8),
      Text([
        if (target != null) '本次目标 $target',
        if (reportedTotal != null) '来源报告 $reportedTotal',
        if (pages != null) '请求 $pages 页',
        if (rejected != null && rejected! > 0) '异常 $rejected 条',
        if (duplicates != null && duplicates! > 0) '重复 $duplicates 条',
        status,
      ].join(' · '), style: theme.textTheme.bodySmall),
      if (knownLikes != null || knownTimes != null) ...[
        const SizedBox(height: 6),
        Text([if (knownLikes != null) '已知点赞 $knownLikes/$total',
          if (knownTimes != null) '已知发布时间 $knownTimes/$total'].join(' · '),
          style: theme.textTheme.bodySmall),
      ],
    ]);
  }

  Widget _value(ThemeData theme, String label, int count) => Column(
    crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('$count', style: theme.textTheme.headlineSmall),
      Text(label, style: theme.textTheme.labelMedium),
    ]);
}
