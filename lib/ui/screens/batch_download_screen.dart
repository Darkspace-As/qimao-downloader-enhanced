import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import '../widgets/book_page_bar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import '../../core/book_downloader.dart';
import '../../enhanced/download/batch_input.dart';
import '../../enhanced/download/download_paths.dart';
import '../../enhanced/download/download_epub.dart';
import '../../enhanced/download/download_settings.dart';
import '../../providers/book_provider.dart';
import '../widgets/review_task_budget_dialog.dart';

class BatchDownloadScreen extends ConsumerStatefulWidget {
  const BatchDownloadScreen({super.key});
  @override
  ConsumerState<BatchDownloadScreen> createState() => _BatchDownloadScreenState();
}

class _BatchDownloadScreenState extends ConsumerState<BatchDownloadScreen> {
  final _input = TextEditingController();
  BatchInput? _parsed;
  final _results = <String, String>{};
  bool _busy = false, _stop = false, _partial = true, _authorized = false;
  String? _error;
  DownloadFormat _format = DownloadFormat.epub;

  @override
  void dispose() { _input.dispose(); super.dispose(); }

  void _parse() {
    setState(() {
      _error = null;
      _parsed = null;
      _results.clear();
      try { _parsed = BatchInput.parse(_input.text); }
      catch (e) { _error = e.toString(); }
    });
  }

  Future<void> _run() async {
    final batch = _parsed;
    if (_busy || batch == null || batch.ids.isEmpty || !_authorized ||
        kIsWeb || ref.read(downloadProvider).isDownloading) {
      return;
    }
    setState(() { _busy = true; _stop = false; _error = null; _results.clear(); });
    try {
      var defaults = await DownloadSettings.load();
      final onlineReviews = await ref.read(reviewConsentProvider.future).catchError((Object _) => false);
      if (!mounted) return;
      if(_format==DownloadFormat.epub&&onlineReviews&&defaults.paragraphReviews){
        final budget=await chooseReviewTaskBudget(context,initial:defaults.continuousRequests,title:'确认每本书的采集额度');
        if(!mounted||budget==null)return;
        defaults=defaults.withContinuousBudget(budget);
      }
      final root = await bookDownloadDirectory(epub: _format == DownloadFormat.epub);
      final api = ref.read(apiClientProvider);
      for (final id in batch.ids) {
        if (!mounted || _stop) break;
        setState(() => _results[id] = '读取书籍资料');
        try {
          var book = await api.fetchBookInfo(id);
          final chapters = await api.fetchChapterList(id);
          if (chapters.isEmpty) throw StateError('未取得章节');
          final metadata = await DownloadSettings.loadBookMetadata(book.bookId);
          book = book.copyWith(catalog: chapters, category: metadata['category'],
            publishedDate: metadata['publishedDate'], publicationStatus: metadata['publicationStatus']);
          final options = DownloadEpubOptions.fromJson(
            defaults.withBookTags(book.bookId, metadata['titleTags']).toJson(), allowWithoutReviews: _partial, authorizedOnlineReviews: _format == DownloadFormat.epub && onlineReviews);
          final extension = _format == DownloadFormat.epub ? 'epub' : 'txt';
          final path = await unusedBookPath(p.join(root.path, '${safeBookFileName(book.title, id)}.$extension'));
          if (!mounted || _stop) break;
          if (ref.read(downloadProvider).isDownloading) throw StateError('另一个下载正在进行');
          setState(() => _results[id] = '${book.title} · 下载中');
          await ref.read(downloadProvider.notifier).startDownload(book: book, format: _format,
            savePath: path, epubOptions: options);
          if (!mounted) return;
          final result = ref.read(downloadProvider);
          setState(() => _results[id] = '${book.title} · ${result.status}');
        } catch (e) {
          if (!mounted) return;
          setState(() => _results[id] = '失败：$e');
        }
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(downloadProvider);
    final parsed = _parsed;
    return PopScope(canPop: !_busy, child: Scaffold(appBar: const BookPageBar('批量导入'),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const Text('粘贴小说 ID 或支持的七猫书籍链接，每行一项，最多 30 本。只下载拥有合法使用权的内容。'),
        const SizedBox(height: 12),
        TextField(controller: _input, enabled: !_busy, maxLength: 24000, maxLines: 7,
          onChanged: (_) => setState(() { _parsed = null; _results.clear(); }),
          decoration: const InputDecoration(labelText: '书籍 ID / 链接', border: OutlineInputBorder())),
        OutlinedButton(onPressed: _busy ? null : _parse, child: const Text('解析并去重')),
        if (parsed != null) ...[
          Text('有效 ${parsed.ids.length} · 重复 ${parsed.duplicates} · 无效 ${parsed.invalid.length}'),
          if (parsed.invalid.isNotEmpty) Text('已忽略：${parsed.invalid.take(10).join("、")}'),
          for (final id in parsed.ids) ListTile(dense: true, title: Text(id),
            subtitle: Text(_results[id] ?? '待下载')),
          const Divider(),
          SegmentedButton<DownloadFormat>(segments: const [
            ButtonSegment(value: DownloadFormat.epub, label: Text('EPUB')),
            ButtonSegment(value: DownloadFormat.singleTxt, label: Text('TXT')),
          ], selected: {_format}, onSelectionChanged: _busy ? null : (v) => setState(() => _format = v.single)),
          CheckboxListTile(title: const Text('确认拥有内容的合法使用权'), value: _authorized,
            onChanged: _busy ? null : (v) => setState(() => _authorized = v ?? false)),
          if (_format == DownloadFormat.epub) const ListTile(title: Text('自动评论收录遵循设置中的授权'), subtitle: Text('默认允许部分导出，正文不因评论缺失而失败。')),
          if (_format == DownloadFormat.epub) CheckboxListTile(title: const Text('评论缺失时允许部分导出'),
            subtitle: const Text('沿用书籍默认配置；不会伪造评论。'),
            value: _partial, onChanged: _busy ? null : (v) => setState(() => _partial = v ?? false)),
        ],
        if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        if (kIsWeb) const Text('批量文件下载暂仅支持原生端。'),
        if (_busy) ...[
          LinearProgressIndicator(value: state.isDownloading ? state.progress.clamp(0.0, 1.0).toDouble() : null),
          Text(state.status),
          OutlinedButton(onPressed: _stop ? null : () => setState(() => _stop = true),
            child: Text(_stop ? '当前任务结束后停止' : '完成当前任务后停止')),
        ],
      ]),
      bottomNavigationBar: SafeArea(child: Padding(padding: const EdgeInsets.all(16),
        child: FilledButton(onPressed: _busy || kIsWeb || state.isDownloading || !_authorized ||
          parsed == null || parsed.ids.isEmpty ? null : _run, child: const Text('确认并依次下载')))),
    ));
  }
}
