import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../models/book.dart';
import '../../providers/reader_tasks.dart';
import '../../enhanced/download/fanqie_service_client.dart';
import '../widgets/reader_book_detail.dart';
import '../widgets/publication_activity.dart';
import 'download_center_screen.dart';

class FanqieNovelScreen extends StatefulWidget {
  const FanqieNovelScreen({super.key});
  @override
  State<FanqieNovelScreen> createState() => _FanqieNovelScreenState();
}

class _FanqieNovelScreenState extends State<FanqieNovelScreen> {
  final _search = TextEditingController();
  final _public = FanqieServiceClient.publicMetadata();
  List<SearchResultBook> _onlineResults = [];
  String _status = '';
  bool _busy = false;
  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _status = '正在获取书籍资料';
    });
    try {
      await action();
    } catch (_) {
      if (mounted) setState(() => _status = '未取到完整资料，请检查网络或稍后重新搜索');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _searchOnline() async {
    final service = _public;
    final keyword = _search.text.trim();
    if (keyword.isEmpty) {
      setState(() => _status = '请输入书名或 ID');
      return;
    }
    FocusScope.of(context).unfocus();
    if (RegExp(r'^[0-9]{1,30}$').hasMatch(keyword)) {
      await _openOnline(keyword);
      return;
    }
    final results = await service.search(keyword);
    if (!mounted) return;
    setState(() {
      _onlineResults = results;
      _status = results.isEmpty ? '未找到小说，请更换关键词' : '找到 ${results.length} 本小说';
    });
  }

  Future<void> _openOnline(String id) async {
    final book = await _public.detail(id);
    if (mounted) await _show(book);
  }

  Future<void> _show(Book book) async {
    setState(() => _status = '');
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ReaderBookDetail(book: book, site: ReaderSite.fanqie),
      ),
    );
  }

  Future<void> _batchImport() async {
    var input = '';
    final raw = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('番茄批量导入'),
        content: TextField(
          onChanged: (value) => input = value,
          maxLines: 6,
          maxLength: 1200,
          decoration: const InputDecoration(
            labelText: '小说 ID（每行一个）',
            hintText: '仅支持数字 ID，最多30本',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, input),
            child: const Text('获取信息'),
          ),
        ],
      ),
    );
    if (!mounted || raw == null) return;
    final ids = raw
        .split(RegExp(r'[\s,，;；]+'))
        .where((s) => s.isNotEmpty)
        .toSet()
        .toList();
    if (ids.isEmpty ||
        ids.length > 30 ||
        ids.any((id) => !RegExp(r'^[0-9]{1,30}$').hasMatch(id))) {
      setState(() => _status = '请输入1–30个有效番茄小说ID');
      return;
    }
    final books = <Book>[];
    for (final id in ids) {
      if (!mounted) return;
      setState(() => _status = '正在获取 ${books.length + 1}/${ids.length} 本资料');
      books.add(await _public.detail(id));
    }
    if (!mounted) return;
    final selection = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('已获取 ${books.length} 本小说'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final b in books)
                  ListTile(
                    title: Text(b.title),
                    subtitle: Text('${b.author} · ${b.catalog.length} 章'),
                    onTap: () => Navigator.pop(ctx, b.bookId),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          if (ProviderScope.containerOf(
                context,
                listen: false,
              ).read(fanqieContentProvider) !=
              null)
            FilledButton(
              onPressed: () => Navigator.pop(ctx, 'all'),
              child: const Text('全部下载 EPUB'),
            ),
        ],
      ),
    );
    if (!mounted) return;
    setState(() => _status = '');
    if (selection == null) return;
    if (selection != 'all') {
      await _show(books.firstWhere((b) => b.bookId == selection));
      return;
    }
    final queue = ProviderScope.containerOf(
      context,
      listen: false,
    ).read(readerTasksProvider.notifier);
    for (final b in books) {
      await queue.enqueue(ReaderSite.fanqie, b, ReaderAction.epub);
    }
    if (mounted) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const DownloadCenterScreen()),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('番茄小说', style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 8),
        const Text('搜索小说，使用书籍设置中的默认配置下载。'),
        const SizedBox(height: 20),
        TextField(
          key: const ValueKey('fanqie-search-box'),
          controller: _search,
          enabled: !_busy,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => _run(_searchOnline),
          decoration: InputDecoration(
            hintText: '在线搜索番茄小说（书名或 ID）',
            prefixIcon: const Icon(Icons.search),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 16,
            ),
            prefixIconConstraints: const BoxConstraints(
              minWidth: 48,
              minHeight: 56,
            ),
            suffixIconConstraints: const BoxConstraints(
              minWidth: 48,
              minHeight: 56,
            ),
            suffixIcon: IconButton(
              tooltip: '在线搜索',
              onPressed: _busy ? null : () => _run(_searchOnline),
              icon: const Icon(Icons.arrow_forward),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: _busy ? null : () => _run(_batchImport),
            child: InputDecorator(
              key: const ValueKey('fanqie-batch-box'),
              decoration: const InputDecoration(
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 16,
                ),
                prefixIcon: Icon(Icons.playlist_add),
                suffixIcon: Icon(Icons.chevron_right),
                prefixIconConstraints: BoxConstraints(
                  minWidth: 48,
                  minHeight: 56,
                ),
                suffixIconConstraints: BoxConstraints(
                  minWidth: 48,
                  minHeight: 56,
                ),
              ),
              child: Text('批量导入', style: Theme.of(context).textTheme.bodyLarge),
            ),
          ),
        ),
        if (!_busy && _status.isNotEmpty) ...[
          const SizedBox(height: 12),
          Semantics(liveRegion: true, child: Text(_status)),
        ],
      ],
    );
    final hasDetail = _onlineResults.isNotEmpty;
    const empty = Card(
      child: Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: Text('请输入小说ID以获取信息')),
      ),
    );
    final detail = Card(
      child: Column(
        children: [
          for (final item in _onlineResults)
            ListTile(
              leading: const Icon(Icons.auto_stories_outlined),
              title: Text(item.title),
              subtitle: Text(item.author),
              trailing: const Icon(Icons.chevron_right),
              onTap: _busy ? null : () => _run(() => _openOnline(item.id)),
            ),
        ],
      ),
    );
    final content = LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
        if (constraints.maxWidth >= 840 &&
            constraints.maxWidth >= 790 * scale &&
            constraints.maxHeight >= 420) {
          return Padding(
            padding: const EdgeInsets.all(24),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: SingleChildScrollView(child: header)),
                const SizedBox(width: 20),
                Expanded(
                  flex: 2,
                  child: hasDetail
                      ? SingleChildScrollView(child: detail)
                      : empty,
                ),
              ],
            ),
          );
        }
        final inset = ((constraints.maxWidth - 680) / 2).clamp(
          16.0,
          double.infinity,
        );
        return ListView(
          padding: EdgeInsets.symmetric(horizontal: inset, vertical: 20),
          children: [
            header,
            const SizedBox(height: 20),
            hasDetail ? detail : empty,
          ],
        );
      },
    );
    return Column(
      children: [
        Expanded(child: content),
        if (_busy)
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: PublicationActivity(_status),
              ),
            ),
          ),
      ],
    );
  }
}
