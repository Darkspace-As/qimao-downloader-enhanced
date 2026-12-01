import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../enhanced/download/qimao_review_client.dart';
import '../../enhanced/download/qimao_review_data.dart';
import '../../enhanced/reviews/review.dart';
import '../../models/book.dart';
import '../../providers/book_provider.dart';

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
  bool _authorized = false;
  String? _message;
  String? _onlineBookCursor;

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
    if (_busy || !_authorized) return;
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
    if (more && (previous == null || _onlineBookCursor == null)) return;
    Map<String, dynamic> raw;
    if (online) {
      raw = await QimaoReviewClient().fetchBook(id, nextId: more ? _onlineBookCursor : null);
    } else {
      final input = await _paste('导入书评响应');
      if (input == null || !mounted) return;
      raw = QimaoReviewImport.decode(input);
    }
    if (!mounted) return;
    final parsed = QimaoReviewImport.book(id, raw);
    if (more && parsed.nextId != null && parsed.nextId == previous!.nextId) {
      throw const FormatException('来源返回重复游标，已停止翻页');
    }
    var result = parsed;
    if (more) {
      final ids = previous!.reviews.map((row) => row.id).whereType<String>().toSet();
      result = QimaoBookReviews(previous.evaluation, [
        ...previous.reviews, ...parsed.reviews.where((row) => row.id == null || ids.add(row.id!)),
      ], nextId: parsed.nextId);
    }
    _save(_session.withBook(result));
    setState(() {
      _onlineBookCursor = online ? parsed.nextId : null;
      _message = '本次载入 ${parsed.reviews.length} 条，累计 ${result.reviews.length} 条书评。';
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
    setState(() => _message = '已载入书评与 ${result.paragraphs.length} 个段落的评论；未验证全量覆盖。');
  });

  Widget _field(TextEditingController controller, String label, {int lines = 1}) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextField(controller: controller, enabled: !_busy, maxLines: lines,
      decoration: InputDecoration(labelText: label, border: const OutlineInputBorder())),
  );

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(qimaoReviewSessionsProvider)[widget.book.bookId];
    final evaluations = {...?ref.watch(qimaoEvaluationCacheProvider)[widget.book.bookId], ...?session?.bookReviews?.evaluation.fields};
    final paragraphs = session?.paragraphs ?? const <(String, String), QimaoParagraphReviews>{};
    final enabled = _authorized && !_busy;
    return Scaffold(appBar: AppBar(title: const Text('书评与段评资料')),
      body: SafeArea(child: ListView(padding: const EdgeInsets.all(16), children: [
        Text(widget.book.title, style: Theme.of(context).textTheme.titleLarge),
        Text('书籍 ID：${widget.book.bookId}'),
        const SizedBox(height: 12),
        const Text('按页读取书评与短评，或查询指定段落的评论。资料保存于本次会话，下载 EPUB 时读取。'),
        CheckboxListTile(title: const Text('确认拥有访问及使用这些评论数据的权限'),
          value: _authorized, onChanged: _busy ? null : (v) => setState(() => _authorized = v ?? false)),
        if (_busy) const LinearProgressIndicator(),
        Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('整本书评价', style: Theme.of(context).textTheme.titleMedium),
          for (final key in ['评分', '评价人数', '评价评论数', '好评率（来源值）'])
            ListTile(dense: true, title: Text(key), trailing: Text(evaluations[key] ?? '未知')),
          Text('已载入书评：${session?.bookReviews?.reviews.length ?? 0} 条（并非评价总人数）'),
          FilledButton.tonal(onPressed: enabled ? () => _book(online: true) : null, child: const Text('查询评分与首批书评')),
          if (_onlineBookCursor != null)
            OutlinedButton(onPressed: enabled ? () => _book(online: true, more: true) : null,
              child: const Text('加载下一页书评')),
          OutlinedButton(onPressed: enabled ? () => _book(online: false) : null, child: const Text('导入书评 JSON')),
          for (final row in session?.bookReviews?.reviews.take(5) ?? const <Review>[])
            ListTile(dense: true, title: Text(row.nickname ?? '匿名'), subtitle: Text(row.body ?? '', maxLines: 4, overflow: TextOverflow.ellipsis)),
        ]))),
        const SizedBox(height: 12),
        Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('段评资料', style: Theme.of(context).textTheme.titleMedium),
          Text('已载入 ${paragraphs.length} 个段落 · ${paragraphs.values.fold<int>(0, (sum, item) => sum + item.reviews.length)} 条评论'),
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
        ]))),
        if (_message != null) Padding(padding: const EdgeInsets.all(12), child: Text(_message!)),
        const Text('首批接口未证明全量覆盖。下载时开启对应收录项，并同意部分导出；评分与人数会独立写入书籍信息。'),
        TextButton(onPressed: _busy || session == null ? null : () {
          final provider = ref.read(qimaoReviewSessionsProvider.notifier);
          provider.state = Map.of(provider.state)..remove(widget.book.bookId);
          setState(() { _onlineBookCursor = null; _message = '本书会话评价资料已清空'; });
        }, child: const Text('清空本书会话资料')),
      ])));
  }
}
