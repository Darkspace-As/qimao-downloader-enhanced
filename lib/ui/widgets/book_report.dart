import 'package:flutter/material.dart';
import '../../enhanced/download/paragraph_coverage.dart';
import '../../enhanced/reviews/review.dart';
import 'book_prompts.dart';
import 'paragraph_coverage_chart.dart';

/// A read-only sheet. Pass only display values, never task objects, source
/// identifiers, paths, or the serialized response.
class BookReportSection {
  const BookReportSection(
    this.title,
    this.rows, {
    this.note = '',
    this.coverage,
  });
  final String title, note;
  final List<(String, String)> rows;
  final ParagraphCoverage? coverage;

  BookField get field {
    final counts = coverage?.counts;
    return BookField(
      title,
      style: 'report',
      help: note,
      actions: [
        if (counts != null)
          for (final item in counts.entries)
            if (item.value > 0)
              {
                'title': ParagraphCoverage.labels[item.key]!,
                'detail': '${item.value} 章',
                'fraction': item.value / coverage!.states.length,
              },
        for (final (label, detail) in rows) {'title': label, 'detail': detail},
      ],
    );
  }
}

Future<List<String>?> showBookReport(
  BuildContext context,
  String title,
  List<BookReportSection> groups,
) => showBookEditor(
  context,
  title,
  [for (final group in groups) group.field],
  confirm: "关闭",
  fallback: () => showDialog<List<String>>(
    context: context,
    builder: (dialog) {
      final text = Theme.of(dialog).textTheme;
      return AlertDialog(
        title: Text(title),
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        content: SizedBox(
          width: 480,
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final group in groups) ...[
                if (group.title.isNotEmpty)
                  Semantics(
                    header: true,
                    child: Text(group.title, style: text.titleMedium),
                  ),
                if (group.coverage case final coverage?)
                  ParagraphCoverageChart(coverage: coverage),
                for (final (label, value) in group.rows)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (label.isNotEmpty)
                          Text(label, style: text.labelLarge),
                        SelectableText(value, style: text.bodyLarge),
                      ],
                    ),
                  ),
                if (group.note.isNotEmpty)
                  Text(group.note, style: text.bodyMedium),
                const SizedBox(height: 16),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('关闭'),
          ),
        ],
      );
    },
  ),
);

Future<List<String>?> showReviewDetail(
  BuildContext context,
  Review row,
) => showBookReport(context, row.type == ReviewType.book ? '书评详情' : '段评详情', [
  BookReportSection(row.nickname ?? '匿名', [
    (
      '',
      row.isRatingOnly ? '仅评分 · ${row.evaluationLabel}（无文字正文）' : row.body ?? '',
    ),
    if (!row.isRatingOnly && row.rating != null) ('来源评分', '${row.rating}'),
    if (row.likes != null) ('点赞', '${row.likes}'),
    if (row.time case final time?)
      (
        '发布时间',
        '${time.toUtc().toIso8601String().substring(0, 16).replaceFirst('T', ' ')} UTC',
      ),
  ]),
]);

Future<List<String>?> showCoverageReport(
  BuildContext context,
  ParagraphCoverage coverage,
  Map<dynamic, dynamic> metrics,
) {
  final historical = ParagraphCoverage.parse(
    metrics['historicalParagraphCoverageV1'],
    expectedChapters: coverage.states.length,
  );
  String count(String key) =>
      metrics[key] is int && metrics[key] >= 0 ? '${metrics[key]} 条' : '未知';
  BookReportSection ranges(String title, ParagraphCoverage value) {
    final spans = value.ranges.take(101).toList();
    return BookReportSection(title, [
      for (final span in spans.take(100))
        (
          '第 ${span.first}${span.first == span.last ? '' : '–${span.last}'} 章',
          ParagraphCoverage.labels[span.state]!,
        ),
    ], note: spans.length > 100 ? '仅显示前 100 个连续范围，统计包含全部章节。' : '');
  }

  final counts = coverage.counts;
  final total = coverage.states.length;
  final next = coverage.suggestedRange();
  return showBookReport(context, '段评收录报告', [
    BookReportSection('当前 EPUB', [
      ('实际写入段评', count('writtenParagraph')),
      if (metrics['writtenParagraphChapters'] is int)
        ('含段评章节', '${metrics['writtenParagraphChapters']} / $total 章'),
      if (metrics['independentReviewCopy'] == true)
        ('', '独立评论新版，未继承原 EPUB 评论。')
      else if (metrics['preservedReviewRows'] != null) ...[
        ('核验保留的原评论（含书评）', count('preservedReviewRows')),
        ('其中原段评', count('preservedParagraphRows')),
        ('新增段评', count('addedParagraphRows')),
      ],
    ], note: '按任务章节顺序统计。达到设置目标并不代表来源已全部收录。'),
    BookReportSection('本轮采集', [
      if (metrics['collectionFirst'] != null)
        (
          '本轮范围',
          '第 ${metrics['collectionFirst']}–${metrics['collectionLast']} 章，其余章节保留原评论，输出全书。',
        ),
      ('已匹配来源段评', count('matchedSourceRows')),
      ('已匹配段落的收录目标', count('matchedTargetRows')),
      if (metrics['rc16PlannedGap'] != null) ...[
        ('识别缺口', count('rc16PlannedGap')),
        if (metrics['rc16SatisfiedScopes'] is int)
          ('已有评论满足目标', '${metrics['rc16SatisfiedScopes']} 段'),
      ],
      ('达到目标或无段评', '${counts['C']! + counts['N']!} / $total 章'),
      if (next != null) ('下一处未完成范围', '第 ${next.$1}–${next.$2} 章'),
    ], coverage: coverage),
    if (metrics['rc16Unmatched'] case final List reasons
        when reasons.isNotEmpty)
      BookReportSection('未匹配原因', [
        for (final reason in reasons.take(100)) ('', reason.toString()),
      ], note: reasons.length > 100 ? '仅显示前 100 条原因。' : ''),
    ranges('本轮章节范围', coverage),
    if (historical != null) ...[
      BookReportSection(
        '跨轮历史来源观察',
        [('曾核验章节', '${total - historical.count('U')} / $total 章')],
        coverage: historical,
        note: '未重新核验的章节沿用历史状态。当前来源可能变化，实际收录以本副本为准。',
      ),
      ranges('历史章节范围', historical),
    ],
  ]);
}
