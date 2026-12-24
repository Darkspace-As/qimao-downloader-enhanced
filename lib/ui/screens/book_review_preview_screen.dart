import 'package:flutter/material.dart';
import '../../enhanced/reviews/review.dart';
import '../../enhanced/reviews/review_exporter.dart';
import '../widgets/book_review_summary.dart';

/// Temporary, local-only experiment result. No requests or writes on this page.
class BookReviewPreviewScreen extends StatefulWidget {
  const BookReviewPreviewScreen({super.key, required this.title, required this.source,
    required this.rows, required this.status, this.target, this.pages,
    this.rejected, this.duplicates, this.reportedTotal});
  final String title, source, status;
  final List<Review> rows;
  final int? target, pages, rejected, duplicates, reportedTotal;

  @override
  State<BookReviewPreviewScreen> createState() => _BookReviewPreviewScreenState();
}

class _BookReviewPreviewScreenState extends State<BookReviewPreviewScreen> {
  ReviewSort _sort = ReviewSort.original;
  String _query = '';
  bool _writtenOnly = false;

  @override
  Widget build(BuildContext context) {
    final rows = widget.rows;
    final written = rows.where((r) => !r.isRatingOnly).length;
    final likes = rows.where((r) => r.likes != null).length;
    final times = rows.where((r) => r.time != null).length;
    final filtered = ReviewExporter.select(rows.where((r) =>
      (!_writtenOnly || !r.isRatingOnly) &&
      '${r.nickname ?? ''} ${r.body ?? ''}'.toLowerCase().contains(_query)), sort: _sort);
    return Scaffold(
      appBar: AppBar(title: Text('${widget.source}书评测试')),
      body: SafeArea(child: ListView.builder(
        padding: const EdgeInsets.all(16),
        itemCount: filtered.length + 1,
        itemBuilder: (context, index) {
          if (index == 0) {
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(widget.title, style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 12),
            Card(child: Padding(padding: const EdgeInsets.all(16),
              child: BookReviewSummary(textCount: written, ratingCount: rows.length - written,
                status: widget.status, target: widget.target, pages: widget.pages,
                rejected: widget.rejected, duplicates: widget.duplicates, reportedTotal: widget.reportedTotal,
                knownLikes: likes, knownTimes: times))),
            const SizedBox(height: 12),
            TextField(onChanged: (value) => setState(() => _query = value.trim().toLowerCase()),
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: '搜索已取得的书评')),
            const SizedBox(height: 8),
            Wrap(spacing: 8, children: [
              _sortChip('原顺序', ReviewSort.original),
              if (likes > 0) _sortChip('点赞排序', ReviewSort.hot),
              if (times > 0) _sortChip('发布时间', ReviewSort.newest),
              FilterChip(label: const Text('仅文字'), selected: _writtenOnly,
                onSelected: (value) => setState(() => _writtenOnly = value)),
            ]),
            Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(
              filtered.isEmpty ? '没有匹配的书评' : '显示 ${filtered.length} 条',
              style: Theme.of(context).textTheme.labelMedium)),
            ]);
          }
          final row = filtered[index - 1];
          return Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(
            crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(row.nickname ?? '匿名', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 6),
              SelectableText(row.isRatingOnly ? '仅评分 · ${row.evaluationLabel}' : row.body ?? ''),
              if (!row.isRatingOnly && row.rating != null) Text('来源评分：${row.rating}'),
              const SizedBox(height: 8),
              Wrap(spacing: 12, runSpacing: 4, children: [
                if (row.likes != null) Text('点赞 ${row.likes}', style: Theme.of(context).textTheme.bodySmall),
                if (row.time != null) Text('${row.time!.toUtc().toIso8601String().substring(0, 16).replaceFirst('T', ' ')} UTC',
                  style: Theme.of(context).textTheme.bodySmall),
              ]),
            ],
          )));
        },
      )),
    );
  }

  Widget _sortChip(String label, ReviewSort sort) => ChoiceChip(
    label: Text(label), selected: _sort == sort,
    onSelected: (_) => setState(() => _sort = sort));
}
