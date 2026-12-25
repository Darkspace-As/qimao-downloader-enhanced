import 'package:flutter/material.dart';
import '../widgets/book_page_bar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../enhanced/reviews/review.dart';
import '../../enhanced/reviews/review_exporter.dart';
import '../../models/book.dart';
import '../../providers/book_provider.dart';
import '../widgets/book_review_summary.dart';

class QimaoEvaluationScreen extends ConsumerStatefulWidget {
  const QimaoEvaluationScreen({super.key, required this.book});
  final Book book;
  @override
  ConsumerState<QimaoEvaluationScreen> createState() => _QimaoEvaluationScreenState();
}

class _QimaoEvaluationScreenState extends ConsumerState<QimaoEvaluationScreen> {
  int _visible = 10;
  ReviewSort _displaySort = ReviewSort.original;
  String _search = '';
  bool _showParagraphs = false;
  bool _showTaskResults = false;

  Widget _stat(String title, String? value) => Expanded(child: Column(
    crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: Theme.of(context).textTheme.labelMedium),
      const SizedBox(height: 6),
      Text(value ?? '未知', style: Theme.of(context).textTheme.titleLarge,
        maxLines: 2, overflow: TextOverflow.ellipsis),
    ]));

  Widget _reviewTile(Review row) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: const CircleAvatar(child: Icon(Icons.person_outline)),
    title: Text(row.nickname ?? '匿名'),
    subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (row.chapterId != null) Text('章节 ${row.chapterId} · 段落 ${(row.anchor?.index ?? 0) + 1}'),
      if (row.rating != null) Text('来源评价等级：${row.rating!.toStringAsFixed(0)}'),
      Text(row.isRatingOnly ? '仅评分（无文字正文）' : row.body ?? '', maxLines: 5, overflow: TextOverflow.ellipsis),
      if (row.likes != null) Text('点赞 ${row.likes}'),
      if (row.time != null) Text('发布时间：${row.time!.toUtc().toIso8601String()}'),
      TextButton(onPressed: () => showDialog<void>(context: context, builder: (dialogContext) =>
        AlertDialog(title: Text(row.nickname ?? '匿名'), content: SingleChildScrollView(child: SelectableText(row.isRatingOnly ? '仅评分 · ${row.evaluationLabel}（无文字正文）' : row.body ?? '')),
          actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('关闭'))])),
        child: const Text('查看全文')),
    ]));

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(qimaoReviewSessionsProvider)[widget.book.bookId];
    final evaluations = {...?ref.watch(qimaoEvaluationCacheProvider)[widget.book.bookId], ...?session?.bookReviews?.evaluation.fields};
    final authorized = ref.watch(reviewConsentProvider).asData?.value ?? false;
    final autoStatus = ref.watch(autoReviewStatusProvider)[widget.book.bookId];
    final task = ref.watch(qimaoTaskReviewsProvider)[widget.book.bookId];
    final rows = _showTaskResults ? (task?.reviews ?? const <Review>[]) : (session?.toDownload(widget.book).reviews ?? const <Review>[]);
    final filtered = ReviewExporter.select(rows.where((row) =>
      row.type == (_showParagraphs ? ReviewType.paragraph : ReviewType.book) &&
      ('${row.nickname ?? ''} ${row.body ?? ''}').toLowerCase().contains(_search)), sort: _displaySort);
    final autoCount = task?.reviews.length ?? 0;
    final autoParagraphs = task?.reviews.where((row) => row.type == ReviewType.paragraph).toList() ?? const <Review>[];
    final byChapter = <String, int>{};
    for (final row in autoParagraphs) {
      if (row.chapterId != null) byChapter.update(row.chapterId!, (n) => n + 1, ifAbsent: () => 1);
    }
    return Scaffold(appBar: const BookPageBar('书评与段评资料'),
      body: SafeArea(child: ListView(padding: const EdgeInsets.all(16), children: [
        Text(widget.book.title, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 12),
        Text(authorized ? '自动评论已启用 · 书评随书籍加载，段评随下载正文匹配。'
          : '自动评论未启用，请在「账号管理」中确认合法访问权限。'),
        if (autoStatus != null) Text(autoStatus),
        Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('整本书评价', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _stat('评分', evaluations['评分']),
            _stat('评价人数', evaluations['评价人数']?.replaceFirst(RegExp(r'人评价$'), '人')),
            _stat('评价记录数（含无文字评分）', evaluations['评价评论数']),
          ]),
          const SizedBox(height: 12),
          for (final key in ['好评率（来源值）', '中评率（来源值）', '差评率（来源值）'])
            if (evaluations[key] != null) Padding(padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(children: [
                Expanded(child: Text(key)),
                Text(evaluations[key]!),
              ])),
          const Text('来源统计与已载入数量不同；评价人数可能是近似展示值。'),
          const Divider(),
          if (session?.bookReviews case final observed?)
            BookReviewSummary(textCount: observed.inSourceOrder.where((r) => !r.isRatingOnly).length,
              ratingCount: observed.inSourceOrder.where((r) => r.isRatingOnly).length,
              reportedTotal: observed.evaluation.commentCount,
              received: observed.received, target: observed.target, pages: observed.pagesRead, rejected: observed.skippedRows,
              knownLikes: observed.inSourceOrder.where((r) => r.likes != null).length,
              knownTimes: observed.inSourceOrder.where((r) => r.time != null).length,
              status: observed.warning ?? (observed.sourceExhausted ? '来源明确结束' :
                observed.target == observed.inSourceOrder.length ? '达到本次收录目标' :
                observed.nextId != null ? '可继续加载' : '本次会话观察'))
          else
            const Text('尚未载入书评'),
        ]))),
        const SizedBox(height: 12),
        Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('段评资料', style: Theme.of(context).textTheme.titleMedium),
          Text('自动匹配：${byChapter.length} 个章节 · ${autoParagraphs.length} 条段评'),
          Text(task == null ? '下载 EPUB 时自动读取正文并匹配段评。'
            : task.paragraphComplete ? '最近任务已满足本次段评设置（或未请求段评）。' : '最近任务部分收录；未匹配的段落不会插入正文。'),
          if (autoParagraphs.isNotEmpty) OutlinedButton(onPressed: () => setState(() {
            _showTaskResults = true; _showParagraphs = true; _visible = 10;
          }), child: const Text('浏览自动匹配段评')),
          if (byChapter.isNotEmpty) ExpansionTile(title: const Text('按章节查看收录数量'), children: [
            for (final chapter in widget.book.catalog.where((ch) => byChapter.containsKey(ch.id)))
              ListTile(dense: true, title: Text(chapter.title), trailing: Text('${byChapter[chapter.id]} 条')),
          ]),
        ]))),
        const SizedBox(height: 12),
        Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('评论浏览', style: Theme.of(context).textTheme.titleMedium),
            Wrap(spacing: 8, children: [
              ChoiceChip(label: const Text('已载入书评/导入资料'), selected: !_showTaskResults,
                onSelected: (_) => setState(() { _showTaskResults = false; _visible = 10; })),
              ChoiceChip(label: Text('最近下载任务（$autoCount）'), selected: _showTaskResults,
                onSelected: task == null ? null : (_) => setState(() { _showTaskResults = true; _visible = 10; })),
            ]),
            if (_showTaskResults && task != null) ...[
              Text('书评：${task.bookComplete ? "满足本次设置" : "部分或未取得"} · 段评：${task.paragraphComplete ? "满足本次设置" : "部分或未取得"}'),
              for (final warning in task.sourceWarnings) Text(warning, style: Theme.of(context).textTheme.bodySmall),
            ],
            Wrap(spacing: 8, children: [
              ChoiceChip(label: const Text('书评'), selected: !_showParagraphs,
                onSelected: (_) => setState(() { _showParagraphs = false; _visible = 10; })),
              ChoiceChip(label: const Text('段评'), selected: _showParagraphs,
                onSelected: (_) => setState(() { _showParagraphs = true; _visible = 10; })),
              ChoiceChip(label: const Text('原顺序'), selected: _displaySort == ReviewSort.original,
                onSelected: (_) => setState(() { _displaySort = ReviewSort.original; _visible = 10; })),
              ChoiceChip(label: const Text('点赞排序'), selected: _displaySort == ReviewSort.hot,
                onSelected: (_) => setState(() { _displaySort = ReviewSort.hot; _visible = 10; })),
            ]),
            if (filtered.any((row) => row.time != null))
              ChoiceChip(label: const Text('已知发布时间'), selected: _displaySort == ReviewSort.newest,
                onSelected: (_) => setState(() { _displaySort = ReviewSort.newest; _visible = 10; })),
            const Text('仅对有明确时区的发布时间排序；未知时间保持原顺序并置后。'),
            TextField(onChanged: (v) => setState(() { _search = v.trim().toLowerCase(); _visible = 10; }),
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), labelText: '搜索已载入评论')),
            Text('匹配 ${filtered.length} 条'),
            for (final row in filtered.take(_visible)) _reviewTile(row),
            if (filtered.length > _visible) TextButton(onPressed: () => setState(() => _visible += 10), child: const Text('显示更多')),
          ]))),
        const Text('评论收录默认允许部分结果；评分和人数独立写入书籍信息。'),
        TextButton(onPressed: (session == null && task == null && evaluations.isEmpty) || ref.watch(downloadProvider).isDownloading ? null : () {
          final provider = ref.read(qimaoReviewSessionsProvider.notifier);
          provider.state = Map.of(provider.state)..remove(widget.book.bookId);
          final taskProvider = ref.read(qimaoTaskReviewsProvider.notifier);
          taskProvider.state = Map.of(taskProvider.state)..remove(widget.book.bookId);
          final cache = ref.read(qimaoEvaluationCacheProvider.notifier);
          cache.state = Map.of(cache.state)..remove(widget.book.bookId);
          ref.read(qimaoCollectorProvider).clearCache();
          setState(() { _showTaskResults=false; });
        }, child: const Text('清空本书会话资料')),
      ])));
  }
}
