import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../enhanced/download/qimao_review_client.dart';
import '../../enhanced/download/download_settings.dart';
import '../../enhanced/download/qimao_review_data.dart';
import '../../enhanced/download/book_review_images.dart';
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
  final _chapter = TextEditingController();
  final _paragraph = TextEditingController();
  final _index = TextEditingController();
  final _text = TextEditingController();
  final _before = TextEditingController();
  final _after = TextEditingController();
  bool _busy = false;
  String? _message;
  String? _onlineBookCursor;
  final _seenBookCursors = <String>{};
  int _bookPages = 0;
  int _visible = 10;
  bool _hot = false;
  ReviewSort _displaySort = ReviewSort.original;
  String _search = '';
  bool _showParagraphs = false;
  bool _showTaskResults = false;

  @override
  void dispose() {
    for (final controller in [_chapter, _paragraph, _index, _text, _before, _after]) {
      controller.dispose();
    }
    super.dispose();
  }

  QimaoReviewSession get _session =>
    ref.read(qimaoReviewSessionsProvider)[widget.book.bookId] ?? const QimaoReviewSession();

  void _save(QimaoReviewSession value) {
    final provider = ref.read(qimaoReviewSessionsProvider.notifier);
    provider.state = {...provider.state, widget.book.bookId: value};
  }

  Future<void> _perform(Future<void> Function() task) async {
    if (_busy || !(await ref.read(reviewConsentProvider.future).catchError((Object _) => false)) || !mounted) return;
    setState(() { _busy = true; _message = null; });
    try { await task(); }
    catch (e) { if (mounted) setState(() => _message = e.toString()); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  Future<String?> _paste(String title) async {
    var value = '';
    return showDialog<String>(context: context, builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: SizedBox(width: 560, child: TextField(maxLines: 10, onChanged: (v) => value = v,
        decoration: const InputDecoration(hintText: '粘贴合法取得的原始 JSON 响应', border: OutlineInputBorder()))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('取消')),
        FilledButton(onPressed: () => Navigator.pop(dialogContext, value), child: const Text('解析')),
      ],
    ));
  }

  Future<void> _book({required bool online, bool more = false}) => _perform(() async {
    final id = widget.book.bookId;
    final previous = _session.bookReviews;
    if (more && (previous?.target == null || _onlineBookCursor == null || _bookPages >= 10)) return;
    Map<String, dynamic> raw;
    final limit = online ? (more ? previous!.target! : (await DownloadSettings.load()).bookReviewLimit) : 10000;
    if (!mounted) return;
    if (online) {
      raw = await QimaoReviewClient().fetchBook(id, nextId: more ? _onlineBookCursor : null, sort: _hot ? '0' : '1');
    } else {
      final input = await _paste('导入书评响应');
      if (input == null || !mounted) return;
      raw = QimaoReviewImport.decode(input);
    }
    if (!mounted) return;
    final parsed = online ? QimaoReviewImport.book(id, raw) : QimaoReviewImport.bookInput(id, raw);
    if (!more) {
      _seenBookCursors.clear();
      _bookPages = 0;
    }
    final window = QimaoBookWindow(limit);
    if ((more || !online) && previous != null) window.add(previous);
    window.add(parsed);
    final repeated = online && parsed.nextId != null && !_seenBookCursors.add(parsed.nextId!);
    final pages = online ? _bookPages + 1 : null;
    final skipped = parsed.skippedRows + (more ? previous!.skippedRows : 0);
    final targetMet = online && window.length >= limit;
    final reason = window.issue ?? (repeated ? '重复分页游标，已停止'
        : parsed.cursorInvalid ? '分页游标格式异常'
        : skipped > 0 ? '部分记录异常，已保留有效评价'
        : !online && window.truncated ? '达到导入数量上限'
        : !online || targetMet ? null
        : parsed.nextId == null && window.length != window.total &&
            (!parsed.sourceExhausted || window.total != null) ? '来源结束或缺少游标，数量未核实'
        : pages == 10 && parsed.nextId != null ? '达到本次分页上限' : null);
    var evaluation = more || (!online && previous != null && parsed.evaluation.fields.isEmpty)
        ? previous!.evaluation : parsed.evaluation;
    if (window.total != null) evaluation = evaluation.withTotal(window.total!);
    final result = QimaoBookReviews(evaluation, window.rows,
      nextId: online && reason == null && !targetMet ? parsed.nextId : null,
      received: online ? (parsed.received ?? 0) + (more ? previous!.received ?? 0 : 0) : null,
      target: online ? limit : null, pagesRead: pages, skippedRows: skipped,
      warning: reason, cursorInvalid: parsed.cursorInvalid,
      sourceExhausted: online && !targetMet && parsed.sourceExhausted && reason == null,
      ratingOnlyRows: window.rows.where((r) => r.isRatingOnly).length);
    _save(_session.withBook(result));
    setState(() {
      if (online) _bookPages++;
      _onlineBookCursor = result.nextId;
      _visible = 10;
      _showTaskResults = false;
      _showParagraphs = false;
      _message = '本页有效 ${parsed.inSourceOrder.length} 条，累计接受 ${result.reviews.length} 条。'
        '${parsed.ratingOnlyRows > 0 ? "其中含 ${result.reviews.where((r) => r.isRatingOnly).length} 条无文字评分。" : ""}';
    });
  });

  Future<void> _singleParagraph({required bool online}) => _perform(() async {
    final chapter = _chapter.text.trim(), paragraph = _paragraph.text.trim();
    final index = int.tryParse(_index.text.trim());
    if (index == null || index < 0 || !widget.book.catalog.any((c) => c.id == chapter) ||
        paragraph.isEmpty || _text.text.trim().isEmpty || _text.text.length > 16000) {
      throw const FormatException('请输入实际章节 ID、段落 ID、原始段落位置（从 0 开始）及原文');
    }
    final anchor = ReviewAnchor(index: index, text: _text.text,
      previousText: _before.text.isEmpty ? null : _before.text,
      nextText: _after.text.isEmpty ? null : _after.text);
    Map<String, dynamic> raw;
    if (online) {
      raw = await QimaoReviewClient().fetchParagraph(widget.book.bookId, chapter, paragraph);
    } else {
      final input = await _paste('导入段评响应');
      if (input == null || !mounted) return;
      raw = QimaoReviewImport.decode(input);
    }
    if (!mounted) return;
    final parsed = QimaoReviewImport.paragraph(book: widget.book, chapterId: chapter,
      paragraphId: paragraph, anchor: anchor, root: raw);
    _save(_session.withParagraph(chapter, paragraph, parsed));
    setState(() => _message = '本段收录 ${parsed.reviews.length} 条，来源报告评论数：${parsed.reportedCount ?? "未知"}。导出时核验段落原文。');
  });

  Future<void> _bulk() => _perform(() async {
    final input = await _paste('导入整份评论资料');
    if (input == null || !mounted) return;
    final root = QimaoReviewImport.decode(input);
    final result = QimaoReviewImport.bundle(widget.book, root);
    _save(result);
    _onlineBookCursor = null;
    _seenBookCursors.clear();
    setState(() => _message = '已载入书评、${BookReviewImages.count(result.reviewImages)} 张评论图片与 ${result.paragraphs.length} 个段落的评论；未验证全量覆盖。');
  });

  Widget _field(TextEditingController controller, String label, {int lines = 1}) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextField(controller: controller, enabled: !_busy, maxLines: lines,
      decoration: InputDecoration(labelText: label, border: const OutlineInputBorder())),
  );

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
    final paragraphs = session?.paragraphs ?? const <(String, String), QimaoParagraphReviews>{};
    final authorized = ref.watch(reviewConsentProvider).asData?.value ?? false;
    final enabled = authorized && !_busy && !ref.watch(downloadProvider).isDownloading;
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
    return Scaffold(appBar: AppBar(title: const Text('书评与段评资料')),
      body: SafeArea(child: ListView(padding: const EdgeInsets.all(16), children: [
        Text(widget.book.title, style: Theme.of(context).textTheme.titleLarge),
        Text('书籍 ID：${widget.book.bookId}'),
        const SizedBox(height: 12),
        Text(authorized ? '自动评论已启用 · 书评随书籍加载，段评随下载正文匹配。'
          : '自动评论未启用，请在「设置」中确认合法访问权限。'),
        if (autoStatus != null) Text(autoStatus),
        if (_busy) const LinearProgressIndicator(),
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
            BookReviewSummary(textCount: observed.reviews.where((r) => !r.isRatingOnly).length,
              ratingCount: observed.reviews.where((r) => r.isRatingOnly).length,
              reportedTotal: observed.evaluation.commentCount,
              received: observed.received, target: observed.target, pages: observed.pagesRead, rejected: observed.skippedRows,
              knownLikes: observed.reviews.where((r) => r.likes != null).length,
              knownTimes: observed.reviews.where((r) => r.time != null).length,
              status: observed.warning ?? (observed.sourceExhausted ? '来源明确结束' :
                observed.target == observed.reviews.length ? '达到本次收录目标' :
                observed.nextId != null ? '可继续加载' : '本次会话观察'))
          else
            const Text('尚未载入书评'),
          Wrap(spacing: 8, children: [
            ChoiceChip(label: const Text('来源最新'), selected: !_hot, onSelected: enabled ? (_) =>
              setState(() { _hot = false; _onlineBookCursor = null; _seenBookCursors.clear(); }) : null),
            ChoiceChip(label: const Text('来源热门'), selected: _hot, onSelected: enabled ? (_) =>
              setState(() { _hot = true; _onlineBookCursor = null; _seenBookCursors.clear(); }) : null),
          ]),
          FilledButton.tonal(onPressed: enabled ? () => _book(online: true) : null, child: const Text('查询评分与首批书评')),
          if (_onlineBookCursor != null)
            OutlinedButton(onPressed: enabled ? () => _book(online: true, more: true) : null,
              child: Text('加载下一页书评（$_bookPages/10）')),
          OutlinedButton(onPressed: enabled ? () => _book(online: false) : null, child: const Text('导入 / 追加书评 JSON（支持多页）')),
          if (session != null && session.reviewImages.isNotEmpty)
            Text('本次会话评论图片：${BookReviewImages.count(session.reviewImages)} 张'),
          OutlinedButton(onPressed: enabled ? _bulk : null, child: const Text('导入书评与图片资料')),
        ]))),
        const SizedBox(height: 12),
        Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('段评资料', style: Theme.of(context).textTheme.titleMedium),
          Text('自动匹配：${byChapter.length} 个章节 · ${autoParagraphs.length} 条段评'),
          Text(task == null ? '下载 EPUB 时自动读取正文并匹配段评，无需填写段落 ID。'
            : task.paragraphComplete ? '最近任务已满足本次段评设置（或未请求段评）。' : '最近任务部分收录；未匹配的段落不会插入正文。'),
          if (autoParagraphs.isNotEmpty) OutlinedButton(onPressed: () => setState(() {
            _showTaskResults = true; _showParagraphs = true; _visible = 10;
          }), child: const Text('浏览自动匹配段评')),
          if (byChapter.isNotEmpty) ExpansionTile(title: const Text('按章节查看收录数量'), children: [
            for (final chapter in widget.book.catalog.where((ch) => byChapter.containsKey(ch.id)))
              ListTile(dense: true, title: Text(chapter.title), trailing: Text('${byChapter[chapter.id]} 条')),
          ]),
          ExpansionTile(title: const Text('高级：手动导入或指定段落'), children: [
          Text('手动资料：${paragraphs.length} 个段落 · ${paragraphs.values.fold<int>(0, (sum, item) => sum + item.reviews.length)} 条评论'),
          const Text('必须使用来源提供的 paragraph_id，不是章节序号或段落行号。'),
          ExpansionTile(title: const Text('添加实际段落及评论'), children: [
            _field(_chapter, '章节 ID'),
            _field(_paragraph, '段落 ID'),
            _field(_index, '原文段落位置（从 0 开始）'),
            _field(_text, '该段原文', lines: 3),
            _field(_before, '上一段原文（可选）', lines: 2),
            _field(_after, '下一段原文（可选）', lines: 2),
            FilledButton.tonal(onPressed: enabled ? () => _singleParagraph(online: true) : null, child: const Text('查询本段首批评论')),
            OutlinedButton(onPressed: enabled ? () => _singleParagraph(online: false) : null, child: const Text('导入本段 JSON')),
          ]),
          OutlinedButton(onPressed: enabled ? _bulk : null, child: const Text('批量导入已有段落映射与评论 JSON')),
          for (final entry in paragraphs.entries.take(10))
            ListTile(dense: true, title: Text('${entry.key.$1} / ${entry.key.$2}'),
              subtitle: Text('收录 ${entry.value.reviews.length} 条 · 来源报告 ${entry.value.reportedCount ?? "未知"} 条')),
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
        if (_message != null) Padding(padding: const EdgeInsets.all(12), child: Text(_message!)),
        const Text('评论收录默认允许部分结果；评分和人数独立写入书籍信息。'),
        TextButton(onPressed: _busy || (session == null && task == null && evaluations.isEmpty) || ref.watch(downloadProvider).isDownloading ? null : () {
          final provider = ref.read(qimaoReviewSessionsProvider.notifier);
          provider.state = Map.of(provider.state)..remove(widget.book.bookId);
          final taskProvider = ref.read(qimaoTaskReviewsProvider.notifier);
          taskProvider.state = Map.of(taskProvider.state)..remove(widget.book.bookId);
          final cache = ref.read(qimaoEvaluationCacheProvider.notifier);
          cache.state = Map.of(cache.state)..remove(widget.book.bookId);
          ref.read(qimaoCollectorProvider).clearCache();
          _seenBookCursors.clear();
          setState(() { _onlineBookCursor = null; _showTaskResults = false; _message = '本书会话评价资料已清空'; });
        }, child: const Text('清空本书会话资料')),
      ])));
  }
}
