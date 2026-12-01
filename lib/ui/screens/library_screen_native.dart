// SSLA v1.0 or later; non-commercial. Added 2026-12-01.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../enhanced/cover_optimizer.dart';
import '../../enhanced/library/library_platform.dart';
import '../../enhanced/library/library_store.dart';
import '../../enhanced/library/library_export.dart';
import '../../enhanced/export_store.dart';
import '../../enhanced/reviews/review.dart';
import '../../enhanced/reviews/review_exporter.dart';
import '../../enhanced/reviews/review_epub_exporter.dart';
import '../../enhanced/reviews/reader_review_index.dart';
import '../../enhanced/txt_exporter.dart';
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
    final reviews = await _store!.readReviews(book.id);
    final progress = await _store!.readProgress(book.id);
    await _store!.markOpened(book.id);
    await _refresh();
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => ParagraphReaderScreen(body: body, reviews: reviews,
        initialProgress: progress, onSave: (value) => _store!.saveProgress(book.id, value)),
    ));
  }


  Future<void> _saveBytes(String name, Uint8List bytes) async {
    if (!mounted) return;
    final path = await FilePicker.platform.saveFile(
      dialogTitle: '保存到文件', fileName: name, bytes: bytes,
      type: FileType.custom, allowedExtensions: [p.extension(name).substring(1)],
    );
    if (path != null && (Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
      await File(path).writeAsBytes(bytes, flush: true);
    }
    if (mounted && path != null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已保存导出文件')));
    }
  }

  Future<bool> _confirm(String title, String message, String action) async {
    if (!mounted) return false;
    return await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: Text(title), content: SingleChildScrollView(child: Text(message)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(action)),
      ],
    )) == true;
  }

  Future<void> _reviews(LibraryBook book) async {
    final reviews = await _store!.readReviews(book.id);
    final body = ReviewToolsBody.parse(await _store!.readSource(book.id));
    final index = ReaderReviewIndex(bookId: book.id, chapters: body.chapters, reviews: reviews);
    final counts = {for (final type in ReviewType.values) type: reviews.where((r) => r.type == type).length};
    if (!mounted) return;
    final action = await showDialog<String>(context: context, builder: (context) => SimpleDialog(
      title: Text('《${book.title}》评论'),
      children: [
        Padding(padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
          child: Text('共 ${reviews.length} 条本地评论\n'
            '书评 ${counts[ReviewType.book]} · 章评 ${counts[ReviewType.chapter]} · 段评 ${counts[ReviewType.paragraph]}\n'
            '未定位 ${index.unlocated.length} 条（保留记录，不猜测位置）')),
        const Padding(padding: EdgeInsets.symmetric(horizontal: 24, vertical: 8),
          child: Text('仅导入有权使用的评论 JSON，bookId 必须与当前书籍完全一致，最多 5 MB / 10000 条。')),
        SimpleDialogOption(onPressed: () => Navigator.pop(context, 'import'), child: const Text('导入 / 替换评论 JSON')),
        SimpleDialogOption(onPressed: () => Navigator.pop(context, 'json'), child: const Text('导出评论 JSON')),
        SimpleDialogOption(onPressed: () => Navigator.pop(context, 'md'), child: const Text('导出评论 Markdown')),
        if (reviews.isNotEmpty)
          SimpleDialogOption(onPressed: () => Navigator.pop(context, 'clear'), child: const Text('清空本书评论')),
        SimpleDialogOption(onPressed: () => Navigator.pop(context), child: const Text('关闭')),
      ],
    ));
    if (!mounted || action == null) return;
    if (action == 'import') {
      final bytes = await _pick(['json'], libraryReviewLimit);
      if (!mounted || bytes == null) return;
      if (reviews.isNotEmpty && !await _confirm('替换评论？',
          '新文件验证通过后将替换本书原有 ${reviews.length} 条评论，不影响正文或其他书籍。', '替换')) {
        return;
      }
      if (!mounted) return;
      final count = await _store!.replaceReviews(book.id, utf8.decode(bytes));
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('已保存 $count 条评论')));
    } else if (action == 'clear') {
      if (await _confirm('清空评论？', '仅删除本书已保存的评论，不删除正文。', '清空') && mounted) {
        await _store!.clearReviews(book.id);
      }
    } else if (action == 'json' || action == 'md') {
      final text = action == 'json' ? ReviewExporter.toJson(reviews) : ReviewExporter.toMarkdown(reviews);
      await _saveBytes('${safeExportName(book.title)}-reviews.$action', Uint8List.fromList(utf8.encode(text)));
    }
  }

  Future<void> _export(LibraryBook book) async {
    final selection = await showDialog<String>(context: context, builder: (context) => SimpleDialog(
      title: const Text('导出电子书'),
      children: [
        const Padding(padding: EdgeInsets.symmetric(horizontal: 24, vertical: 8),
          child: Text('沿用高级离线导出中已保存的排版及 CSS，EPUB 使用书库封面；TXT 仅导出正文。')),
        for (final entry in const {
          'txt': 'TXT 正文',
          'disabled': 'EPUB3 · 仅正文',
          'appendix': 'EPUB3 · 评论附录',
          'linked': 'EPUB3 · 双向评论链接',
          'groupedFootnotes': 'EPUB3 · 分组段评脚注',
        }.entries)
          SimpleDialogOption(onPressed: () => Navigator.pop(context, entry.key), child: Text(entry.value)),
        SimpleDialogOption(onPressed: () => Navigator.pop(context), child: const Text('取消')),
      ],
    ));
    if (selection == null || !mounted) return;
    final format = selection == 'txt' ? LibraryExportFormat.txt : LibraryExportFormat.epub;
    final mode = selection == 'txt' ? ReviewEpubMode.disabled : ReviewEpubMode.values.byName(selection);
    final source = await _store!.readSource(book.id);
    final reviews = mode == ReviewEpubMode.disabled ? const <Review>[] : await _store!.readReviews(book.id);
    final support = await getApplicationSupportDirectory();
    final settings = ExportStore(Directory(p.join(support.path, 'enhanced-export')));
    final prefs = await settings.loadPreferences();
    final cssEnabled = prefs['customCssEnabled'] as bool? ?? prefs.containsKey('css');
    final result = await exportLibraryBook(book: book, source: source, format: format,
      reviews: reviews, reviewMode: mode, txt: await settings.loadTxt(), epub: await settings.loadEpub(),
      css: cssEnabled ? prefs['css'] as String? : null);
    if (!mounted) return;
    if (result.warnings.isNotEmpty && !await _confirm('导出警告',
      '${result.warnings.take(10).join('\n')}\n共 ${result.warnings.length} 条警告。请确认是否仍保存当前结果。', '仍然保存')) {
      return;
    }
    if (!mounted) return;
    await _saveBytes(result.name, result.bytes);
  }


  Future<void> _backup({LibraryBook? book}) async {
    final bytes = await _store!.backup(bookId: book?.id);
    if (!mounted) return;
    final name = book == null ? 'qimao-library-backup.json' : '${safeExportName(book.title)}-backup.json';
    await _saveBytes(name, bytes);
  }

  Future<void> _restore() async {
    final bytes = await _pick(['json'], libraryBackupLimit);
    if (bytes == null || !mounted) return;
    if (!await _confirm('恢复书库备份？', '仅恢复自有或获授权内容，已有书籍 ID 将跳过；不会覆盖当前数据。', '恢复')) return;
    if (!mounted) return;
    final result = await _store!.restoreBackup(bytes);
    await _refresh();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('恢复 ${result.restored} 本，跳过 ${result.skipped} 本已有书籍')));
    }
  }

  Future<void> _importTxt() async {
    final result = await FilePicker.platform.pickFiles(type: FileType.custom,
      allowedExtensions: ['txt'], withData: false);
    if (result == null || !mounted) return;
    final selected = result.files.single;
    if (selected.path == null || selected.size > librarySourceLimit) {
      throw const FormatException('请选择 10 MB 以内的 UTF-8 TXT');
    }
    final file = File(selected.path!);
    if (await file.length() > librarySourceLimit) throw const FormatException('TXT 过大');
    final bytes = await file.readAsBytes();
    if (bytes.length > librarySourceLimit) throw const FormatException('TXT 过大');
    final text = utf8.decode(bytes).replaceFirst(RegExp('^\uFEFF'), '');
    if (text.trim().isEmpty) throw const FormatException('TXT 无正文');
    var title = p.basenameWithoutExtension(selected.name);
    var author = '';
    if (!mounted) return;
    final confirm = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('导入 TXT'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Text('仅限自有或获授权文本；按整本正文作为一个章节导入，不猜测章节结构。'),
        TextFormField(initialValue: title, decoration: const InputDecoration(labelText: '书名'), onChanged: (v) => title = v),
        TextFormField(decoration: const InputDecoration(labelText: '作者（可留空）'), onChanged: (v) => author = v),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('导入')),
      ],
    ));
    if (confirm != true || !mounted) return;
    await _store!.importSource(jsonEncode({
      'bookId': 'txt-${sha256.convert(utf8.encode(text))}',
      'title': title, 'author': author,
      'chapters': [{'id': 'body', 'title': '正文', 'content': text}],
    }));
    await _refresh();
  }

  Future<void> _files() async {
    final action = await showDialog<String>(context: context, builder: (context) => SimpleDialog(
      title: const Text('书库文件管理'),
      children: [
        SimpleDialogOption(onPressed: () => Navigator.pop(context, 'json'), child: const Text('导入正文 JSON')),
        SimpleDialogOption(onPressed: () => Navigator.pop(context, 'txt'), child: const Text('导入 UTF-8 TXT')),
        SimpleDialogOption(onPressed: () => Navigator.pop(context, 'backup'), child: const Text('备份整库 JSON')),
        SimpleDialogOption(onPressed: () => Navigator.pop(context, 'restore'), child: const Text('恢复书库备份')),
        const Padding(padding: EdgeInsets.all(16), child: Text('备份仅包含书库及其关联数据，不包含任务队列或全局设置；文件未加密，请妥善保管。')),
      ],
    ));
    if (!mounted) return;
    switch (action) {
      case 'json': await _import();
      case 'txt': await _importTxt();
      case 'backup': await _backup();
      case 'restore': await _restore();
      default: break;
    }
  }

  Future<void> _remove(LibraryBook book) async {
    final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('删除书籍？'),
      content: Text('从本地书库删除《${book.title}》及其正文、评论、封面和分类标签。原始导入文件与任务记录不受影响。'),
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
          TextButton(onPressed: _busy ? null : () => _run(() => _reviews(book)), child: const Text('评论')),
          TextButton(onPressed: _busy ? null : () => _run(() => _export(book)), child: const Text('导出')),
          TextButton(onPressed: _busy ? null : () => _run(() => _organize(book)), child: const Text('整理')),
          TextButton(onPressed: _busy ? null : () => _run(() => _cover(book)), child: const Text('换封面')),
          if (cover != null) TextButton(onPressed: _busy ? null : () => _run(() async {
            await _store!.setCover(book.id, null); await _refresh();
          }), child: const Text('移除封面')),
          TextButton(onPressed: _busy ? null : () => _run(() => _backup(book: book)), child: const Text('备份')),
          TextButton(onPressed: _busy ? null : () => _run(() async {
            final source = await _store!.readSource(book.id);
            await _saveBytes('${safeExportName(book.title)}-source.json', Uint8List.fromList(utf8.encode(source)));
          }), child: const Text('原文 JSON')),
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
        IconButton(tooltip: '书库文件管理', icon: const Icon(Icons.folder_open), onPressed: _busy || _store == null ? null : () => _run(_files)),
      ]),
      body: SafeArea(child: ListView(padding: const EdgeInsets.all(20), children: [
        if (_busy) const LinearProgressIndicator(),
        const SizedBox(height: 12),
        Text('本地书架', style: Theme.of(context).textTheme.headlineSmall),
        Text('共 ${_books.length} 本 · 当前 ${visible.length} 本'),
        const Text('导入自有或获授权的正文 JSON，最多 10 MB、5000 章；阅读时自动加载该书已导入的本地评论。'),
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
