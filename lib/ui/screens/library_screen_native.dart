// SSLA v1.0 or later; non-commercial. Added 2026-12-01.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../enhanced/cover_optimizer.dart';
import '../../enhanced/library/library_platform.dart';
import '../../enhanced/library/library_store.dart';
import 'paragraph_reader_screen.dart';
import 'review_tools_body.dart';

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key, this.openStore = openLocalLibrary});
  final Future<LibraryStore> Function() openStore;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  LibraryStore? _store;
  List<LibraryBook> _books = [];
  bool _busy = false, _favorites = false;
  String _query = '';
  String? _error, _category, _tag;
  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    _run(_load);
  }

  @override
  void dispose() {
    _search.dispose();
    final store = _store;
    if (store != null) unawaited(store.close());
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (!mounted || _busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      await action();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _load() async {
    if (_store == null) {
      final store = await widget.openStore();
      if (!mounted) { await store.close(); return; }
      _store = store;
    }
    await _refresh();
  }

  Future<void> _refresh() async {
    final books = await _store!.list();
    if (!mounted) return;
    setState(() {
      _books = books;
      if (_category != null && !books.any((b) => b.category == _category)) _category = null;
      if (_tag != null && !books.any((b) => b.tags.contains(_tag))) _tag = null;
    });
  }

  Future<Uint8List?> _pick(List<String> extensions, int limit) async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom, allowedExtensions: extensions, withData: false,
    );
    if (result == null || !mounted) return null;
    final picked = result.files.single;
    if (picked.path == null || picked.size > limit) throw const FormatException('文件无法读取或超过大小限制');
    final file = File(picked.path!);
    if (await file.length() > limit) throw const FormatException('文件超过大小限制');
    final bytes = await file.readAsBytes();
    if (bytes.length > limit) throw const FormatException('文件超过大小限制');
    return bytes;
  }

  Future<void> _import() async {
    final bytes = await _pick(['json'], librarySourceLimit);
    if (!mounted || bytes == null) return;
    await _store!.importSource(utf8.decode(bytes));
    await _refresh();
  }

  Future<void> _organize(LibraryBook book) async {
    var category = book.category;
    var tags = book.tags.join(', ');
    final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: Text('整理《${book.title}》'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextFormField(initialValue: category, decoration: const InputDecoration(labelText: '分类'),
          onChanged: (value) => category = value),
        const SizedBox(height: 12),
        TextFormField(initialValue: tags, decoration: const InputDecoration(labelText: '标签（逗号分隔）'),
          onChanged: (value) => tags = value),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('保存')),
      ],
    ));
    if (confirmed != true || !mounted) return;
    await _store!.organize(book.id, category, tags.split(RegExp('[,，]')));
    await _refresh();
  }

  Future<void> _cover(LibraryBook book) async {
    final bytes = await _pick(['png', 'jpg', 'jpeg'], 5 * 1024 * 1024);
    if (!mounted || bytes == null) return;
    final image = await optimizeCover(bytes, maxDimension: 480);
    if (!mounted) return;
    await _store!.setCover(book.id, image);
    await _refresh();
  }

  Future<void> _read(LibraryBook book) async {
    final source = await _store!.readSource(book.id);
    final body = ReviewToolsBody.parse(source);
    await _store!.markOpened(book.id);
    await _refresh();
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => ParagraphReaderScreen(body: body, reviews: const []),
    ));
  }

  Future<void> _remove(LibraryBook book) async {
    final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('删除书籍？'),
      content: Text('从本地书库删除《${book.title}》及其正文、封面和分类标签。原始导入文件与任务记录不受影响。'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('删除')),
      ],
    ));
    if (confirmed != true || !mounted) return;
    await _store!.remove(book.id);
    await _refresh();
  }

  Widget _bookCard(LibraryBook book) {
    final scheme = Theme.of(context).colorScheme;
    final cover = book.cover;
    return Card(child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ClipRRect(borderRadius: BorderRadius.circular(10), child: SizedBox(
            width: 66, height: 88,
            child: cover == null
                ? ColoredBox(color: scheme.secondaryContainer, child: Icon(Icons.menu_book, color: scheme.onSecondaryContainer))
                : Image.memory(cover, fit: BoxFit.cover,
                    errorBuilder: (_, error, stack) => const Icon(Icons.broken_image_outlined)),
          )),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(book.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleMedium),
            Text(book.author.isEmpty ? '作者未提供' : book.author, maxLines: 1, overflow: TextOverflow.ellipsis),
            Text('${book.chapterCount} 章 · ${(book.sourceBytes / 1024).toStringAsFixed(1)} KB'),
            Text(book.category.isEmpty ? '未分类' : book.category, maxLines: 1, overflow: TextOverflow.ellipsis),
          ])),
          IconButton(
            tooltip: book.favorite ? '取消收藏' : '收藏',
            icon: Icon(book.favorite ? Icons.star : Icons.star_border),
            onPressed: _busy ? null : () => _run(() async {
              await _store!.setFavorite(book.id, !book.favorite);
              await _refresh();
            }),
          ),
        ]),
        if (book.tags.isNotEmpty) Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Wrap(spacing: 6, children: [
            for (final tag in book.tags) Chip(label: Text(tag), visualDensity: VisualDensity.compact),
          ]),
        ),
        const SizedBox(height: 8),
        Text(book.lastOpened == null ? '尚未打开' : '最近阅读：${book.lastOpened!.toLocal().toString().split('.').first}'),
        Wrap(spacing: 4, children: [
          FilledButton.tonal(onPressed: _busy ? null : () => _run(() => _read(book)), child: const Text('阅读')),
          TextButton(onPressed: _busy ? null : () => _run(() => _organize(book)), child: const Text('整理')),
          TextButton(onPressed: _busy ? null : () => _run(() => _cover(book)), child: const Text('换封面')),
          if (cover != null) TextButton(onPressed: _busy ? null : () => _run(() async {
            await _store!.setCover(book.id, null); await _refresh();
          }), child: const Text('移除封面')),
          TextButton(onPressed: _busy ? null : () => _run(() => _remove(book)), child: const Text('删除')),
        ]),
      ]),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final query = _query.trim().toLowerCase();
    final categories = _books.map((b) => b.category).where((c) => c.isNotEmpty).toSet().toList()..sort();
    final tags = _books.expand((b) => b.tags).toSet().toList()..sort();
    final visible = _books.where((book) {
      final fields = [book.title, book.author, book.id, book.category, ...book.tags];
      return (!_favorites || book.favorite) &&
          (_category == null || book.category == _category) &&
          (_tag == null || book.tags.contains(_tag)) &&
          (query.isEmpty || fields.any((value) => value.toLowerCase().contains(query)));
    }).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('我的书库'), actions: [
        IconButton(tooltip: '刷新书库', icon: const Icon(Icons.refresh), onPressed: _busy ? null : () => _run(_load)),
        IconButton(tooltip: '导入正文 JSON', icon: const Icon(Icons.add), onPressed: _busy || _store == null ? null : () => _run(_import)),
      ]),
      body: SafeArea(child: ListView(padding: const EdgeInsets.all(20), children: [
        if (_busy) const LinearProgressIndicator(),
        const SizedBox(height: 12),
        Text('本地书架', style: Theme.of(context).textTheme.headlineSmall),
        Text('共 ${_books.length} 本 · 当前 ${visible.length} 本'),
        const Text('导入自有或获授权的正文 JSON，最多 10 MB、5000 章；当前阅读入口不自动加载评论。'),
        const SizedBox(height: 16),
        if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        if (_store == null && !_busy)
          OutlinedButton(onPressed: () => _run(_load), child: const Text('重新加载书库')),
        TextField(controller: _search, decoration: const InputDecoration(
          labelText: '搜索书库', prefixIcon: Icon(Icons.search),
        ), onChanged: (value) => setState(() => _query = value)),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilterChip(label: const Text('仅收藏'), selected: _favorites,
            onSelected: (value) => setState(() => _favorites = value)),
          ChoiceChip(label: const Text('全部分类'), selected: _category == null,
            onSelected: (_) => setState(() => _category = null)),
          for (final category in categories)
            ChoiceChip(label: Text(category), selected: _category == category,
              onSelected: (_) => setState(() => _category = category)),
        ]),
        if (tags.isNotEmpty) Wrap(spacing: 8, children: [
          ChoiceChip(label: const Text('全部标签'), selected: _tag == null,
            onSelected: (_) => setState(() => _tag = null)),
          for (final tag in tags)
            ChoiceChip(label: Text(tag), selected: _tag == tag,
              onSelected: (_) => setState(() => _tag = tag)),
        ]),
        const SizedBox(height: 12),
        if (visible.isEmpty && !_busy)
          const Padding(padding: EdgeInsets.symmetric(vertical: 32), child: Center(child: Text('暂无符合条件的书籍'))),
        LayoutBuilder(builder: (context, constraints) {
          final columns = constraints.maxWidth >= 1000 ? 3 : constraints.maxWidth >= 640 ? 2 : 1;
          final width = (constraints.maxWidth - (columns - 1) * 12) / columns;
          return Wrap(spacing: 12, runSpacing: 12, children: [
            for (final book in visible) SizedBox(width: width, child: _bookCard(book)),
          ]);
        }),
      ])),
    );
  }
}
