import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'package:swiftcat_downloader/enhanced/reviews/review.dart';
import 'package:swiftcat_downloader/enhanced/reviews/review_exporter.dart';
import 'package:swiftcat_downloader/enhanced/reviews/review_epub_exporter.dart';
import 'package:swiftcat_downloader/enhanced/reviews/review_store.dart';
import 'package:swiftcat_downloader/ui/screens/review_tools_body.dart';
import 'package:swiftcat_downloader/ui/screens/paragraph_reader_screen.dart';

/// Optional I/O injection keeps widget tests local and independent of plugins.
class ReviewToolsScreen extends StatefulWidget {
  const ReviewToolsScreen({super.key, this.pickJson, this.saveBytes});
  final Future<String?> Function()? pickJson;
  final Future<String?> Function(String name, Uint8List bytes)? saveBytes;

  @override
  State<ReviewToolsScreen> createState() => _ReviewToolsScreenState();
}

class _ReviewToolsScreenState extends State<ReviewToolsScreen> {
  ReviewBatch? _batch;
  ReviewToolsBody? _body;
  String? _bookId, _chapterId, _error, _message, _savedPath;
  bool _busy = false;
  int _page = 0;
  static const _pageSize = 30;
  List<String> _warnings = [];
  ReviewSort _sort = ReviewSort.original;

  List<Review> get _selected => ReviewExporter.select(
    _batch?.reviews ?? const <Review>[], bookId: _bookId,
    chapterId: _chapterId, sort: _sort,
  );

  Future<void> _run(Future<void> Function() action) async {
    if (_busy || !mounted) return;
    setState(() { _busy = true; _error = null; _message = null; });
    try {
      await action();
    } catch (error) {
      if (mounted) setState(() => _error = '操作失败：$error\n仅影响评论工具，原小说导出不受影响。');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _pick() async {
    if (widget.pickJson != null) return widget.pickJson!();
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom, allowedExtensions: ['json'], withData: true,
    );
    if (result == null || !mounted) return null;
    final file = result.files.single;
    const limit = 20 * 1024 * 1024;
    if (file.size > limit) throw const FormatException('JSON 文件超过 20 MB');
    final bytes = file.bytes ?? (file.path == null ? null : await File(file.path!).readAsBytes());
    if (bytes == null) throw const FormatException('无法读取文件');
    if (bytes.length > limit) throw const FormatException('JSON 文件超过 20 MB');
    return utf8.decode(bytes);
  }

  Future<void> _importReviews() async {
    final text = await _pick();
    if (text == null || !mounted) return;
    final batch = ReviewBatch.importJson(text.replaceFirst(RegExp('^\uFEFF'), ''));
    setState(() {
      // Never leave old, exportable comments behind after a rejected import.
      _batch = batch; _bookId = null; _chapterId = null; _page = 0;
      _savedPath = null; _warnings = [];
      _message = '已接受 ${batch.reviews.length} 条评论；issues ${batch.issues.length}。异常记录不会导出。';
    });
  }

  Future<void> _importBody() async {
    final text = await _pick();
    if (text == null || !mounted) return;
    final body = ReviewToolsBody.parse(text);
    setState(() {
      _body = body; _warnings = [];
      _message = '已导入正文 ${body.bookId}，${body.chapters.length} 章；仅用于本工具定位与独立 EPUB。';
    });
  }

  Future<void> _save(String name, Uint8List bytes) async {
    if (!mounted) return;
    setState(() => _savedPath = null);
    final callback = widget.saveBytes;
    final path = callback != null ? await callback(name, bytes) :
      await FilePicker.platform.saveFile(
        dialogTitle: '保存到文件', fileName: name, bytes: bytes,
        type: FileType.custom, allowedExtensions: [p.extension(name).substring(1)],
      );
    if (callback == null && path != null &&
        (Platform.isLinux || Platform.isMacOS || Platform.isWindows)) {
      await File(path).writeAsBytes(bytes, flush: true);
    }
    if (mounted) {
      setState(() {
        _savedPath = path;
        _message = path == null ? '已取消保存' : '已保存到文件';
      });
    }
  }

  Future<void> _export(bool markdown) async {
    final rows = _selected;
    final text = markdown ? ReviewExporter.toMarkdown(rows) : ReviewExporter.toJson(rows);
    await _save('reviews.${markdown ? 'md' : 'json'}', Uint8List.fromList(utf8.encode(text)));
  }

  Future<void> _snapshot() async {
    final rows = _selected;
    final ids = rows.map((r) => r.bookId).toSet();
    if (rows.isEmpty || ids.length != 1 || ids.single == null || ids.single!.trim().isEmpty) {
      throw const FormatException('快照需要当前筛选内所有评论具有同一非空 bookId，请先按书籍筛选');
    }
    final document = jsonDecode(ReviewExporter.toJson(rows)) as Map<String, dynamic>;
    final root = await getApplicationSupportDirectory();
    final file = await ReviewStore(Directory(p.join(root.path, 'review-tools')))
      .save(ids.single!, document);
    if (mounted) setState(() => _message = '合法评论快照已独立保存：${file.path}');
  }

  Future<void> _exportEpub(ReviewEpubMode mode) async {
    final body = _body!;
    if (body.title == null || body.title!.trim().isEmpty ||
        body.author == null || body.author!.trim().isEmpty ||
        body.chapters.keys.any((id) => (body.titles[id] ?? '').trim().isEmpty)) {
      throw const FormatException('EPUB 需要正文 title、author 以及每章 title，不能用猜测信息补全');
    }
    final result = ReviewEpubExporter().export(EpubBook(
      identifier: body.bookId, title: body.title!, author: body.author!,
      chapters: body.chapters.entries.map((e) => EpubChapter(
        id: e.key, title: body.titles[e.key]!, content: e.value.join('\n'),
      )).toList(),
    ), reviews: _selected, mode: mode);
    if (!mounted) return;
    setState(() => _warnings = result.warnings);
    await _save('reviews-${mode.name}.epub', result.bytes);
  }

  String _location(Review review) {
    if (_body == null) return '尚未导入正文';
    if (review.bookId != _body!.bookId) return 'unmatched · bookId 缺失或不一致';
    final paragraphs = _body!.chapters[review.chapterId];
    if (paragraphs == null) return 'unmatched · 章节 ID 缺失或不存在';
    final anchor = review.anchor;
    if (anchor == null) return 'unmatched · 缺少 anchor';
    final match = anchor.locate(paragraphs);
    switch (match.status) {
      case AnchorStatus.exact:
      case AnchorStatus.moved:
        return 'matched · ${match.status.name} · 段落下标 ${match.index}';
      case AnchorStatus.ambiguous:
        return 'ambiguous · 候选下标 ${match.candidates.join(', ')}';
      case AnchorStatus.unmatched:
        return 'unmatched · 原段落不存在或正文变化';
    }
  }

  Widget _filter(String label, String? value, Iterable<String> values, ValueChanged<String?> changed) {
    // Integer menu keys avoid collisions with real IDs, including empty strings.
    final ids = values.toSet().toList()..sort();
    return DropdownButtonFormField<int>(
      key: ValueKey('$label:$value:${ids.join('|')}'),
      initialValue: value == null ? -1 : ids.indexOf(value),
      isExpanded: true,
      decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
      items: [const DropdownMenuItem(value: -1, child: Text('全部')),
        for (var i = 0; i < ids.length; i++) DropdownMenuItem(value: i,
          child: Text(ids[i].isEmpty ? '（空字符串 ID）' : ids[i], overflow: TextOverflow.ellipsis))],
      onChanged: _busy ? null : (index) => changed(index == null || index < 0 ? null : ids[index]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final batch = _batch;
    final selected = _selected;
    final chapters = (batch?.reviews ?? const <Review>[])
      .where((r) => _bookId == null || r.bookId == _bookId)
      .map((r) => r.chapterId).whereType<String>();
    final start = _page * _pageSize;
    final visible = selected.skip(start).take(_pageSize).toList();
    final paragraphs = selected.where((r) => r.type == ReviewType.paragraph).toList();
    final locations = _body == null ? <String>[] : paragraphs.map(_location).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('独立评论工具')),
      body: SafeArea(child: Column(children: [
        if (_busy) const LinearProgressIndicator(),
        Expanded(child: SingleChildScrollView(padding: const EdgeInsets.all(16),
          child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 800),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Card(child: Padding(padding: EdgeInsets.all(16), child: Text(
                '在线来源尚未确认 / 当前仅用户导入\n仅选择您自有或获授权的本地评论 JSON，不联网抓取评论。评论异常不影响原小说导出。'))),
              if (_error != null) SelectableText(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              if (_message != null) Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: SelectableText(_message!)),
              if (_savedPath != null) SelectableText('保存位置：$_savedPath'),
              FilledButton.icon(onPressed: _busy ? null : () => _run(_importReviews),
                icon: const Icon(Icons.file_open), label: const Text('选择评论 JSON')),
              const ExpansionTile(title: Text('评论 JSON 格式（UTF-8，最大 20 MB）'), children: [
                Padding(padding: EdgeInsets.all(12), child: SelectableText(
                  '{"version":1,"reviews":[{"type":"book","bookId":"b1","body":"评论正文"},{"type":"chapter","bookId":"b1","chapterId":"c1","body":"章评"}]}\n'
                  'type 为 book/chapter/paragraph。段评可含 anchor（index/text/hash/previousText/nextText），hash 须为规范化文本的 SHA256。未知字段及错误记录列入 issues；缺失昵称、时间、评分等不会补造。')),
              ]),
              if (batch != null) ...[
                Text('合法评论 ${batch.reviews.length} 条', style: Theme.of(context).textTheme.titleLarge),
                Text('book ${batch.reviews.where((r) => r.type == ReviewType.book).length} · '
                  'chapter ${batch.reviews.where((r) => r.type == ReviewType.chapter).length} · '
                  'paragraph ${batch.reviews.where((r) => r.type == ReviewType.paragraph).length}'),
                ExpansionTile(title: Text('异常 issues (${batch.issues.length})'), children: [
                  if (batch.issues.isEmpty) const ListTile(title: Text('无异常')),
                  for (final issue in batch.issues) ListTile(dense: true,
                    title: SelectableText('${issue.index == null ? '文档' : 'reviews[${issue.index}]'}：${issue.message}')),
                ]),
                const SizedBox(height: 12),
                _filter('书籍 ID', _bookId, batch.reviews.map((r) => r.bookId).whereType<String>(), (v) => setState(() {
                  _bookId = v; _chapterId = null; _page = 0;
                })),
                const SizedBox(height: 12),
                _filter('章节 ID', _chapterId, chapters, (v) => setState(() { _chapterId = v; _page = 0; })),
                const Text('选择章节后仅包含该章评论与段评，不包含 book 评论。全部保留缺失 ID 的记录。'),
                DropdownButton<ReviewSort>(value: _sort, isExpanded: true,
                  items: const [
                    DropdownMenuItem(value: ReviewSort.original, child: Text('原始顺序')),
                    DropdownMenuItem(value: ReviewSort.hot, child: Text('点赞从高到低（缺失末尾）')),
                    DropdownMenuItem(value: ReviewSort.newest, child: Text('最新优先（缺失末尾）')),
                  ], onChanged: _busy ? null : (v) => setState(() { _sort = v!; _page = 0; })),
                Text('当前筛选 ${selected.length} 条；以下保存与快照作用于当前筛选的全部记录，不限预览页。'),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  FilledButton(onPressed: _busy || selected.isEmpty ? null : () => _run(() => _export(false)), child: const Text('JSON 保存到文件')),
                  FilledButton(onPressed: _busy || selected.isEmpty ? null : () => _run(() => _export(true)), child: const Text('Markdown 保存到文件')),
                  OutlinedButton(onPressed: _busy || selected.isEmpty ? null : () => _run(_snapshot), child: const Text('保存合法评论快照')),
                ]),
              ],
              const Divider(height: 32),
              OutlinedButton.icon(onPressed: _busy ? null : () => _run(_importBody),
                icon: const Icon(Icons.menu_book_outlined), label: const Text('可选：导入正文 JSON')),
              const ExpansionTile(title: Text('正文格式与定位规则'), children: [
                Padding(padding: EdgeInsets.all(12), child: SelectableText(
                  '{"bookId":"b1","title":"书名","author":"作者","chapters":[{"id":"c1","title":"第一章","paragraphs":["第一段","第二段"]}]}\n'
                  '每章提供 paragraphs 字符串数组或 content 字符串（二选一）。content 按换行拆段，保留空行，下标从 0 开始。仅匹配相同 bookId 和章节 ID；不凭旧下标猜测重复文本。正文导入失败保留上次成功正文。\n'
                  '独立 EPUB 必须提供书名、作者、章标题。当前只导出纯文本，不接入高级导出页的封面、插图或设置；EPUB 引擎排版后会重新定位，最终结果以导出警告为准。')),
              ]),
              if (_body != null) ...[
                Text('正文：${_body!.bookId} · ${_body!.chapters.length} 章'),
                Text('阅读范围：完整导入正文；评论范围：书籍 ${_bookId ?? '全部'} / 章节 ${_chapterId ?? '全部'}，当前筛选 ${selected.length} 条（不限预览页）。仅同 bookId 且成功定位的段评显示在段落旁；无评论也可阅读。'),
                FilledButton.icon(
                  key: const ValueKey('open-paragraph-reader'),
                  onPressed: _busy ? null : () => Navigator.of(context).push<void>(
                    MaterialPageRoute(builder: (_) => ParagraphReaderScreen(
                      body: _body!, reviews: List<Review>.unmodifiable(selected),
                    )),
                  ),
                  icon: const Icon(Icons.chrome_reader_mode_outlined),
                  label: const Text('正文阅读与段评'),
                ),
                Text('当前筛选段评定位：matched ${locations.where((s) => s.startsWith('matched')).length} · '
                  'ambiguous ${locations.where((s) => s.startsWith('ambiguous')).length} · '
                  'unmatched ${locations.where((s) => s.startsWith('unmatched')).length}'),
                TextButton(onPressed: _busy ? null : () => setState(() { _body = null; _warnings = []; }), child: const Text('移除定位正文')),
                const Text('EPUB 保留完整正文，仅带入当前筛选且 bookId 与正文一致的评论。附录模式不插入正文链接；linked 模式提供定位链接和返回正文链接。'),
                const Text('段评数量脚注模式：同一段落只显示一个数量入口，数量为实际导入且当前筛选、成功定位到该段的评论条数，不是在线评论总数。阅读器可能显示脚注弹窗或跳转，不保证截图中的弹层效果；在线评论仍不支持。'),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  OutlinedButton(onPressed: _busy ? null : () => _run(() => _exportEpub(ReviewEpubMode.appendix)), child: const Text('附录 EPUB 保存到文件')),
                  OutlinedButton(onPressed: _busy ? null : () => _run(() => _exportEpub(ReviewEpubMode.linked)), child: const Text('linked EPUB 保存到文件')),
                  OutlinedButton(onPressed: _busy ? null : () => _run(() => _exportEpub(ReviewEpubMode.groupedFootnotes)), child: const Text('段评数量脚注 EPUB')),
                ]),
              ],
              if (_warnings.isNotEmpty) ExpansionTile(initiallyExpanded: true,
                title: Text('EPUB 警告 (${_warnings.length})'),
                children: [for (final warning in _warnings) ListTile(title: SelectableText(warning))]),
              const Divider(height: 32),
              if (batch == null) const Text('尚未导入评论。选择 JSON 后显示真实数据，不提供示例评论冒充结果。'),
              if (batch != null && selected.isEmpty) const Text('当前没有可导出的合法评论。'),
              for (var i = 0; i < visible.length; i++) Card(child: Padding(
                padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${start + i + 1} · ${visible[i].type.name}', style: Theme.of(context).textTheme.titleMedium),
                  Text('bookId: ${visible[i].bookId ?? '未提供'} · chapterId: ${visible[i].chapterId ?? '未提供'}'),
                  if (visible[i].id != null) Text('ID: ${visible[i].id}'),
                  if (visible[i].nickname != null) Text('昵称：${visible[i].nickname}'),
                  if (visible[i].source != null) Text('导入文件声明来源：${visible[i].source}（未经在线确认）'),
                  if (visible[i].rating != null) Text('评分：${visible[i].rating}'),
                  if (visible[i].likes != null) Text('点赞：${visible[i].likes}'),
                  if (visible[i].time != null) Text('时间：${visible[i].time!.toIso8601String()}'),
                  if (visible[i].parentId != null) Text('父评论：${visible[i].parentId}'),
                  SelectableText(visible[i].body ?? '（未提供评论正文）'),
                  if (visible[i].type == ReviewType.paragraph) Text(_location(visible[i])),
                ]))),
              if (selected.isNotEmpty) Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                IconButton(tooltip: '上一页', onPressed: _busy || _page == 0 ? null : () => setState(() => _page--), icon: const Icon(Icons.chevron_left)),
                Text('${_page + 1} / ${(selected.length / _pageSize).ceil()}'),
                IconButton(tooltip: '下一页', onPressed: _busy || start + _pageSize >= selected.length ? null : () => setState(() => _page++), icon: const Icon(Icons.chevron_right)),
              ]),
            ]),
          )),
        )),
      ])),
    );
  }
}
