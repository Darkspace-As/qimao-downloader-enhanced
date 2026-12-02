// Online-only Fanqie UI; temporary data exists only during a confirmed download.
import 'dart:io';
import 'package:crypto/crypto.dart';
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
  final _public = FanqieServiceClient.publicMetadata();
  FanqieServiceClient? _service;
  List<SearchResultBook> _onlineResults = [];
  Book? _onlineBook;
  String _status = '输入书名或原书 ID，实时查询官网公开书籍。正文和书评下载需连接可用的自有服务。';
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
      if (mounted) setState(() => _status = '在线请求或导出未完成。请检查网络、来源可用性及章节范围；不会使用本地资料替代。');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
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
    final service = _service ?? _public;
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
    final book = await (_service ?? _public).detail(id);
    if (!mounted) return;
    setState(() {
      _onlineBook = book; _onlineResults = [];
      _first.text = '1';
      _last.text = '${book.catalog.length > FanqieServiceClient.maxChapters ? FanqieServiceClient.maxChapters : book.catalog.length}';
      _status = '目录 ${book.catalog.length} 章；每次最多 60 章，仅官网可见范围。';
    });
  }

  Future<void> _downloadOnline(bool epub) async {
    final service = _service;
    if (service == null) {
      setState(() => _status = '实时搜索不需要服务；下载正文与书评需要可用的自有只读服务。');
      return;
    }
    final book = _onlineBook!;
    final first = int.tryParse(_first.text) ?? 0, last = int.tryParse(_last.text) ?? 0;
    final confirmed = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('确认下载并导出'),
      content: const Text('仅获取当前有权保存的官网可见正文；EPUB 按书屿设置收录书评。权限错误或限流立即停止，不保证 App 全文。'),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('确认'))],
    ));
    if (confirmed != true || !mounted) return;
    final settings = await DownloadSettings.load();
    final bundle = await service.download(book, first, last,
      reviewLimit: epub && settings.bookReviews ? settings.bookReviewLimit : 0,
      onStatus: (status) { if (mounted) setState(() => _status = status); });
    if (!mounted) return;
    await _export(bundle, epub);
  }

  Future<void> _export(FanqieNovelBundle bundle, bool epub) async {
    const first = 1;
    final last = bundle.book.catalog.length;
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
        'message': '番茄官网可见范围导出（自有服务）', 'progress': 1.0, 'completedChapters': book.catalog.length,
        'reviewFinalized': true, 'bytes': await DownloadHistory.outputBytes(path), 'outputModified': await DownloadHistory.outputModified(path),
        'finishedAt': DateTime.now().toUtc().toIso8601String()});
      final description = result == null ? 'TXT 正文' : '书评 ${result.bookReviewCount} 条';
      if (mounted) setState(() => _status = '已保存 ${p.basename(path)}；$description。本次临时资料已释放。');
    } catch (_) {
      if (saved) {
        if (mounted) setState(() => _status = '文件已保存：${p.basename(path)}；历史记录保存失败，请在文件 App 查看。');
      } else {
        await DownloadHistory.update(id, {...record, 'status': '失败', 'message': '在线下载导出失败'});
        rethrow;
      }
    } finally {
      await temp.delete(recursive: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final header = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('番茄小说', style: Theme.of(context).textTheme.headlineSmall),
      const SizedBox(height: 8),
      const Text('实时在线搜索、章节目录及小说下载'),
      Card(child: ListTile(leading: const Icon(Icons.link), title: const Text('连接番茄只读服务'),
        subtitle: Text(_service == null ? '仅搜索无需连接；正文与书评下载需连接' : '已连接（会话内）'),
        onTap: _busy ? null : () => _run(_connect))),
      const SizedBox(height: 20),
      TextField(controller: _search, enabled: !_busy, onSubmitted: (_) => _run(_searchOnline),
        decoration: InputDecoration(labelText: '在线搜索番茄小说', hintText: '书名或书籍 ID', prefixIcon: const Icon(Icons.search),
          suffixIcon: IconButton(tooltip: '在线搜索', onPressed: _busy ? null : () => _run(_searchOnline), icon: const Icon(Icons.arrow_forward)))),
      const SizedBox(height: 12),
      if (_busy) const LinearProgressIndicator(),
      Text(_status),
    ]);
    final detail = Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (_onlineBook != null) ...[
        Text(_onlineBook!.title, style: Theme.of(context).textTheme.titleLarge),
        Text('${_onlineBook!.author} · ${_onlineBook!.catalog.length} 章'),
        TextField(controller: _first, enabled: !_busy, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: '起始章')),
        TextField(controller: _last, enabled: !_busy, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: '结束章（最多 60 章）')),
        if (_service == null)
          const Text('公开查询只提供元数据；请连接自有服务下载正文和书评。'),
        FilledButton(onPressed: _busy ? null : () => _run(() => _downloadOnline(true)), child: const Text('下载并导出 EPUB（含书评）')),
        OutlinedButton(onPressed: _busy ? null : () => _run(() => _downloadOnline(false)), child: const Text('下载并导出 TXT')),
      ] else if (_onlineResults.isNotEmpty) ...[
        for (final item in _onlineResults) ListTile(title: Text(item.title), subtitle: Text(item.author),
          onTap: _busy ? null : () => _run(() => _openOnline(item.id))),
      ] else
        const Text('输入书名开始实时搜索'),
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
