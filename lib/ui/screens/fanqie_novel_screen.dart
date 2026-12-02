// Original local-only import/export page. Not a port of unpublished code.
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import '../../enhanced/download/fanqie_novel_bundle.dart';
import '../../enhanced/download/download_settings.dart';
import '../../enhanced/download/download_paths.dart';
import '../../enhanced/download/download_history.dart';
import '../../enhanced/txt_exporter.dart';

class FanqieNovelScreen extends StatefulWidget {
  const FanqieNovelScreen({super.key});
  @override
  State<FanqieNovelScreen> createState() => _FanqieNovelScreenState();
}
class _FanqieNovelScreenState extends State<FanqieNovelScreen> {
  final _search = TextEditingController(), _first = TextEditingController(text: '1'), _last = TextEditingController();
  FanqieNovelBundle? _bundle;
  String _query = '', _status = '在线来源尚未接入。现可导入有权使用的小说正文及书评。';
  bool _busy = false;
  @override
  void dispose() {
    _search.dispose(); _first.dispose(); _last.dispose(); super.dispose();
  }
  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try { await action(); }
    catch (_) {
      if (mounted) setState(() => _status = '操作未完成，请检查资料、章节范围与空间；未删除原资料。');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
  Future<void> _import() async {
    final selected = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['json'], withData: false);
    final path = selected?.files.single.path;
    if (path == null || !mounted) return;
    final file = File(path);
    if (await file.length() > FanqieNovelBundle.maxBytes) throw const FormatException('文件过大');
    final bundle = FanqieNovelBundle.parse(await file.readAsString());
    if (!mounted) return;
    setState(() {
      _bundle = bundle; _query = ''; _search.clear();
      _first.text = '1'; _last.text = '${bundle.book.catalog.length}';
      _status = '已导入 ${bundle.book.catalog.length} 章、${bundle.reviews.length} 条书评（仅本地资料）。';
    });
  }
  void _release(String status) {
    if (!mounted) return;
    setState(() {
      _bundle = null; _query = ''; _search.clear(); _first.text = '1'; _last.clear();
      _status = status;
    });
  }
  Future<void> _export(bool epub) async {
    final bundle = _bundle!;
    final first = int.tryParse(_first.text) ?? 0, last = int.tryParse(_last.text) ?? 0;
    final book = bundle.selectBook(first, last);
    final settings = await DownloadSettings.load();
    final result = epub ? bundle.exportEpub(settings, first, last) : null;
    final bytes = result?.bytes ?? TxtExporter().merged(book, bundle.chapters);
    final dir = await bookDownloadDirectory(epub: epub);
    final ext = epub ? 'epub' : 'txt';
    final path = await unusedBookPath(p.join(dir.path, '番茄-${safeBookFileName(book.title, book.bookId)}.$ext'));
    final record = <String, dynamic>{'source': 'fanqie', 'bookId': book.bookId, 'title': book.title, 'author': book.author,
      'format': epub ? 'epub' : 'singleTxt', 'path': path, 'requestedChapters': book.catalog.length,
      'status': '进行中', 'progress': 0.0, 'startedAt': DateTime.now().toUtc().toIso8601String()};
    final id = await DownloadHistory.begin(record);
    final temp = await dir.createTemp('.fanqie-export-');
    var saved = false;
    try {
      final pending = File(p.join(temp.path, 'output.$ext'));
      await pending.writeAsBytes(bytes, flush: true);
      if (await pending.length() != bytes.length ||
          (await sha256.bind(pending.openRead()).first).toString() != sha256.convert(bytes).toString()) {
        throw StateError('文件校验失败');
      }
      if (await FileSystemEntity.type(path, followLinks: false) != FileSystemEntityType.notFound) throw StateError('目标文件已存在');
      await pending.rename(path);
      saved = true;
      final warnings = result?.warnings ?? const <String>[];
      await DownloadHistory.update(id, {...record, 'status': warnings.isEmpty ? '完成' : '部分完成',
        'message': '番茄本地资料导出（在线来源未接入）', 'progress': 1.0, 'completedChapters': book.catalog.length,
        'reviewFinalized': true, 'bytes': await DownloadHistory.outputBytes(path), 'outputModified': await DownloadHistory.outputModified(path),
        'finishedAt': DateTime.now().toUtc().toIso8601String()});
      final description = result == null ? 'TXT 正文' : '书评 ${result.bookReviewCount} 条';
      _release('已保存 ${p.basename(path)}；$description。本次临时资料已释放。');
    } catch (_) {
      if (saved) {
        _release('文件已保存：${p.basename(path)}；历史记录保存失败，请在文件 App 查看。');
      } else {
        await DownloadHistory.update(id, {...record, 'status': '失败', 'message': '本地导出失败'});
        rethrow;
      }
    } finally {
      await temp.delete(recursive: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final book = _bundle?.book;
    final header = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('番茄小说', style: Theme.of(context).textTheme.headlineSmall),
      const SizedBox(height: 8),
      const Text('小说及书评 · 本地导出可用，在线来源未接入'),
      const SizedBox(height: 20),
      TextField(controller: _search, enabled: !_busy, onSubmitted: (v) => setState(() => _query = v.trim().toLowerCase()),
        decoration: InputDecoration(labelText: '搜索已导入小说', hintText: '书名、作者或 ID（仅本地）', prefixIcon: const Icon(Icons.search),
          suffixIcon: IconButton(tooltip: '搜索番茄本地资料', onPressed: _busy ? null : () => setState(() => _query = _search.text.trim().toLowerCase()), icon: const Icon(Icons.arrow_forward)))),
      const SizedBox(height: 12),
      Card(child: ListTile(leading: const Icon(Icons.file_open), title: const Text('导入番茄小说资料'),
        subtitle: const Text('授权 JSON · 正文与真实书评'), trailing: const Icon(Icons.chevron_right), onTap: _busy ? null : () => _run(_import))),
      const ExpansionTile(title: Text('资料格式'), children: [
        Padding(padding: EdgeInsets.all(12), child: SelectableText(
          '{"version":1,"source":"fanqie","bookId":"123","title":"原创示例","author":"作者","chapters":[{"id":"1","title":"第一章","content":"原创正文"}],"reviews":[{"type":"book","source":"fanqie","bookId":"123","id":"r1","body":"原创书评"}]}')),
      ]),
      if (_busy) const LinearProgressIndicator(),
      Text(_status),
    ]);
    final detail = Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (book == null || (_query.isNotEmpty && !'${book.title} ${book.author} ${book.bookId}'.toLowerCase().contains(_query)))
        const Text('暂无匹配的本地小说资料')
      else ...[
        Text(book.title, style: Theme.of(context).textTheme.titleLarge),
        Text('${book.author} · ${book.catalog.length} 章 · ${_bundle!.reviews.length} 条本地书评'),
        const SizedBox(height: 12),
        const Text('选择导出章节范围（使用书籍设置中的 EPUB 排版及书评数量）'),
        Row(children: [
          Expanded(child: TextField(controller: _first, enabled: !_busy, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: '起始章'))),
          const SizedBox(width: 12),
          Expanded(child: TextField(controller: _last, enabled: !_busy, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: '结束章'))),
        ]),
        const SizedBox(height: 12),
        FilledButton(onPressed: _busy ? null : () => _run(() => _export(true)), child: const Text('导出 EPUB（含书评）')),
        OutlinedButton(onPressed: _busy ? null : () => _run(() => _export(false)), child: const Text('导出 TXT 正文')),
      ],
    ])));
    return LayoutBuilder(builder: (context, constraints) {
      if (constraints.maxWidth >= 720) {
        return Padding(padding: const EdgeInsets.all(24), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: SingleChildScrollView(child: header)), const SizedBox(width: 20),
          Expanded(flex: 2, child: SingleChildScrollView(child: detail)),
        ]));
      }
      return ListView(padding: const EdgeInsets.all(20), children: [header, const SizedBox(height: 20), detail]);
    });
  }
}
