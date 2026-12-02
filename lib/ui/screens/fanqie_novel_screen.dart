// Original local-only import/export page. Not a port of unpublished code.
import 'dart:io';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import '../../enhanced/download/fanqie_novel_bundle.dart';
import '../../enhanced/download/fanqie_service_client.dart';
import '../../models/book.dart';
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
  FanqieServiceClient? _service;
  List<SearchResultBook> _onlineResults = [];
  Book? _onlineBook;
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
  Future<void> _connect() async {
    final address = TextEditingController(), token = TextEditingController();
    try {
      final confirmed = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
        title: const Text('连接自有番茄只读服务'),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('兼容 fysh1010/mcp-server-fanqie 公开 HTTP 契约。电脑本机或自有受保护 HTTPS 服务；仅访问有权保存的内容。令牌仅本次会话使用。'),
          TextField(controller: address, decoration: const InputDecoration(labelText: '服务根地址')),
          TextField(controller: token, obscureText: true, decoration: const InputDecoration(labelText: '服务访问令牌')),
        ])),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('连接'))],
      ));
      if (confirmed != true || !mounted) return;
      final service = FanqieServiceClient.connect(address.text, token.text);
      final health = await service.read('/health', {});
      if (health['status'] != 'ok' || health['mode'] != 'direct_website') throw const FormatException('不兼容的服务');
      if (!mounted) return;
      setState(() {
        _service = service; _onlineResults = []; _onlineBook = null;
        _status = '已连接自有服务。仅支持官网可见正文与书评。';
      });
    } finally { address.dispose(); token.dispose(); }
  }

  Future<void> _searchOnline() async {
    final service = _service!;
    final keyword = _search.text.trim();
    if (RegExp(r'^[0-9]{1,30}$').hasMatch(keyword)) {
      await _openOnline(keyword);
      return;
    }
    final results = await service.search(keyword);
    if (!mounted) return;
    setState(() { _onlineResults = results; _onlineBook = null; _status = '返回 ${results.length} 条搜索结果（首屏，不代表全站范围）'; });
  }

  Future<void> _openOnline(String id) async {
    final book = await _service!.detail(id);
    if (!mounted) return;
    setState(() {
      _onlineBook = book; _onlineResults = []; _bundle = null;
      _first.text = '1';
      _last.text = '${book.catalog.length > FanqieServiceClient.maxChapters ? FanqieServiceClient.maxChapters : book.catalog.length}';
      _status = '目录 ${book.catalog.length} 章；每次最多 60 章，仅官网可见范围。';
    });
  }

  Future<void> _downloadOnline(bool epub) async {
    final book = _onlineBook!;
    final first = int.tryParse(_first.text) ?? 0, last = int.tryParse(_last.text) ?? 0;
    final confirmed = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('确认下载并导出'),
      content: const Text('仅获取当前有权保存的官网可见正文；EPUB 按灵猫设置收录书评。权限错误或限流立即停止，不保证 App 全文。'),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('确认'))],
    ));
    if (confirmed != true || !mounted) return;
    final settings = await DownloadSettings.load();
    final bundle = await _service!.download(book, first, last,
      reviewLimit: epub && settings.bookReviews ? settings.bookReviewLimit : 0,
      onStatus: (status) { if (mounted) setState(() => _status = status); });
    if (!mounted) return;
    setState(() {
      _bundle = bundle; _onlineBook = null; _query = '';
      _first.text = '1'; _last.text = '${bundle.book.catalog.length}';
    });
    await _export(epub);
  }

  Future<void> _importTxt() async {
    final chosen = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['txt'], withData: false);
    final path = chosen?.files.single.path;
    if (path == null || !mounted) return;
    final file = File(path);
    if (await file.length() > FanqieNovelBundle.maxBytes) throw const FormatException('文件过大');
    final id = TextEditingController();
    final title = TextEditingController(text: p.basenameWithoutExtension(path));
    final author = TextEditingController(text: '未知作者');
    try {
      if (!mounted) return;
      final confirmed = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
        title: const Text('导入已下载的番茄 TXT'),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('填写原书 ID，用于绑定同书评价。仅导入有权使用的作品。'),
          TextField(controller: id, decoration: const InputDecoration(labelText: '番茄原书 ID')),
          TextField(controller: title, decoration: const InputDecoration(labelText: '书名')),
          TextField(controller: author, decoration: const InputDecoration(labelText: '作者')),
        ])),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('导入'))],
      ));
      if (confirmed != true || !mounted) return;
      final text = utf8.decode(await file.readAsBytes());
      final bundle = FanqieNovelBundle.fromTxt(text, id: id.text.trim(), title: title.text.trim(), author: author.text.trim());
      if (!mounted) return;
      setState(() {
        _bundle = bundle; _query = ''; _search.clear();
        _first.text = '1'; _last.text = '${bundle.book.catalog.length}';
        _status = '已载入 ${bundle.book.catalog.length} 章 TXT。可追加同书评价，再自定义 EPUB。';
      });
    } finally { id.dispose(); title.dispose(); author.dispose(); }
  }

  Future<void> _importReviews() async {
    final bundle = _bundle!;
    final chosen = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['json'], withData: false);
    final path = chosen?.files.single.path;
    if (path == null || !mounted) return;
    final file = File(path);
    if (await file.length() > FanqieNovelBundle.maxBytes) throw const FormatException('文件过大');
    final updated = bundle.withReviewFile(await file.readAsString());
    if (!mounted) return;
    setState(() {
      _bundle = updated;
      _status = '已载入 ${updated.reviews.length} 条同书评价；使用灵猫书籍设置。';
    });
  }

  /// Save the existing EPUB as-is; do not parse or execute imported content.
  Future<void> _saveExistingEpub() async {
    final chosen = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['epub'], withData: false);
    final path = chosen?.files.single.path;
    if (path == null || !mounted) return;
    final source = File(path);
    final size = await source.length();
    if (size <= 0 || size > FanqieNovelBundle.maxBytes) throw const FormatException('EPUB 超过 20 MiB 或为空');
    final bytes = await source.readAsBytes();
    // EPUB OCF requires the stored mimetype first. This is a header check,
    // not a complete EPUB conformance or security audit.
    if (bytes.length < 58 || bytes[0] != 0x50 || bytes[1] != 0x4b ||
        bytes[2] != 3 || bytes[3] != 4 || bytes[8] != 0 || bytes[9] != 0 ||
        bytes[26] != 8 || bytes[27] != 0 || bytes[28] != 0 || bytes[29] != 0 ||
        ascii.decode(bytes.sublist(30, 38), allowInvalid: true) != 'mimetype' ||
        ascii.decode(bytes.sublist(38, 58), allowInvalid: true) != 'application/epub+zip') {
      throw const FormatException('非标准 EPUB 文件头');
    }
    final dir = await bookDownloadDirectory(epub: true);
    final target = await unusedBookPath(p.join(dir.path, '番茄-${safeExportName(p.basenameWithoutExtension(path))}.epub'));
    final temp = await dir.createTemp('.fanqie-handoff-');
    try {
      final pending = File(p.join(temp.path, 'book.epub'));
      await pending.writeAsBytes(bytes, flush: true);
      if ((await sha256.bind(pending.openRead()).first).toString() != sha256.convert(bytes).toString()) {
        throw StateError('文件校验失败');
      }
      if (await FileSystemEntity.type(target, followLinks: false) != FileSystemEntityType.notFound) {
        throw StateError('目标已存在');
      }
      await pending.rename(target);
      if (mounted) setState(() => _status = '已原样保存 ${p.basename(target)}；原文件已有评论与排版保持不变。');
    } finally { await temp.delete(recursive: true); }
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
        'message': bundle.websiteVisible ? '番茄官网可见范围导出（自有服务）' : '番茄本地资料导出', 'progress': 1.0, 'completedChapters': book.catalog.length,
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
      const Text('小说及书评 · 自有只读服务 / 本地导出'),
      Card(child: ListTile(leading: const Icon(Icons.link), title: const Text('连接番茄只读服务'),
        subtitle: Text(_service == null ? '尚未连接' : '已连接（会话内）'),
        onTap: _busy ? null : () => _run(_connect))),
      const SizedBox(height: 20),
      TextField(controller: _search, enabled: !_busy, onSubmitted: (v) { if (_service == null) { setState(() => _query = v.trim().toLowerCase()); } else { _run(_searchOnline); } },
        decoration: InputDecoration(labelText: _service == null ? '搜索已导入小说' : '搜索番茄小说', hintText: '书名、作者或 ID', prefixIcon: const Icon(Icons.search),
          suffixIcon: IconButton(tooltip: '搜索番茄本地资料', onPressed: _busy ? null : () { if (_service == null) { setState(() => _query = _search.text.trim().toLowerCase()); } else { _run(_searchOnline); } }, icon: const Icon(Icons.arrow_forward)))),
      const SizedBox(height: 12),
      Card(child: ListTile(leading: const Icon(Icons.file_open), title: const Text('导入番茄小说资料'),
        subtitle: const Text('授权 JSON · 正文与真实书评'), trailing: const Icon(Icons.chevron_right), onTap: _busy ? null : () => _run(_import))),
      Card(child: Column(children: [
        ListTile(leading: const Icon(Icons.description_outlined), title: const Text('导入已下载的 TXT'),
          subtitle: const Text('使用已有下载结果，自定义 EPUB'), onTap: _busy ? null : () => _run(_importTxt)),
        const Divider(height: 1),
        ListTile(leading: const Icon(Icons.book_outlined), title: const Text('保存已下载的 EPUB'),
          subtitle: const Text('原样保留已有评论与排版'), onTap: _busy ? null : () => _run(_saveExistingEpub)),
      ])),
      const ExpansionTile(title: Text('资料格式'), children: [
        Padding(padding: EdgeInsets.all(12), child: SelectableText(
          '{"version":1,"source":"fanqie","bookId":"123","title":"原创示例","author":"作者","chapters":[{"id":"1","title":"第一章","content":"原创正文"}],"reviews":[{"type":"book","source":"fanqie","bookId":"123","id":"r1","body":"原创书评"}]}')),
      ]),
      if (_busy) const LinearProgressIndicator(),
      Text(_status),
    ]);
    final detail = Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (_onlineBook != null) ...[
        Text(_onlineBook!.title, style: Theme.of(context).textTheme.titleLarge),
        Text('${_onlineBook!.author} · ${_onlineBook!.catalog.length} 章'),
        TextField(controller: _first, enabled: !_busy, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: '起始章')),
        TextField(controller: _last, enabled: !_busy, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: '结束章（最多 60 章）')),
        FilledButton(onPressed: _busy ? null : () => _run(() => _downloadOnline(true)), child: const Text('下载并导出 EPUB（含书评）')),
        OutlinedButton(onPressed: _busy ? null : () => _run(() => _downloadOnline(false)), child: const Text('下载并导出 TXT')),
      ] else if (_onlineResults.isNotEmpty) ...[
        for (final item in _onlineResults) ListTile(title: Text(item.title), subtitle: Text(item.author),
          onTap: _busy ? null : () => _run(() => _openOnline(item.id))),
      ] else if (book == null || (_query.isNotEmpty && !'${book.title} ${book.author} ${book.bookId}'.toLowerCase().contains(_query)))
        const Text('暂无匹配的本地小说资料')
      else ...[
        Text(book.title, style: Theme.of(context).textTheme.titleLarge),
        Text('${book.author} · ${book.catalog.length} 章 · ${_bundle!.reviews.length} 条本地书评'),
        const SizedBox(height: 12),
        OutlinedButton.icon(onPressed: _busy ? null : () => _run(_importReviews),
          icon: const Icon(Icons.comment_outlined), label: const Text('追加同书书评 JSON')),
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
