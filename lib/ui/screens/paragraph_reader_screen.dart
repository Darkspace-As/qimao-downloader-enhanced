import 'dart:async';
import 'package:flutter/material.dart';
import '../widgets/book_actions.dart';
import '../widgets/book_page_bar.dart';
import '../../enhanced/library/reading_state.dart';

import '../../enhanced/reviews/reader_review_index.dart';
import '../../enhanced/reviews/review.dart';
import 'review_tools_body.dart';

/// Functional reader, not a pixel reproduction of a reference screenshot.
class ParagraphReaderScreen extends StatefulWidget {
  final ReviewToolsBody body;
  final List<Review> reviews;

  final ReadingState? initialProgress;
  final Future<void> Function(ReadingState)? onSave;
  const ParagraphReaderScreen({super.key, required this.body, required this.reviews,
    this.initialProgress, this.onSave});

  @override
  State<ParagraphReaderScreen> createState() => _ParagraphReaderScreenState();
}

class _ParagraphReaderScreenState extends State<ParagraphReaderScreen> {
  late ReaderReviewIndex _index;
  String? _chapterId;
  final Map<String, ScrollController> _controllers = {};
  double _fontSize = 20;
  double _lineHeight = 1.7;
  bool _settings = false, _immersive = false, _showComments = true;
  String _background = 'system', _font = 'system';
  final Map<String, double> _bookmarks = {};
  Timer? _saveTimer;
  Future<void> _writes = Future.value();
  String? _saveError;
  double _initialOffset = 0;
  PageStorageBucket _scrollBucket = PageStorageBucket();

  @override
  void initState() {
    super.initState();
    final saved = widget.initialProgress;
    if (saved != null) {
      _chapterId = saved.chapterId;
      _initialOffset = saved.offset;
      _fontSize = saved.fontSize;
      _lineHeight = saved.lineHeight;
      _background = saved.background;
      _font = saved.font;
      _showComments = saved.showComments;
      _bookmarks.addAll(saved.bookmarks);
    }
    _refresh();
  }

  double _offset() {
    final controller = _controllers[_chapterId];
    return controller != null && controller.hasClients
        ? controller.offset.clamp(0.0, 1e9).toDouble() : _initialOffset;
  }

  Future<void> _saveNow() {
    _saveTimer?.cancel();
    final callback = widget.onSave;
    final chapter = _chapterId;
    if (callback == null || chapter == null) return Future.value();
    final snapshot = ReadingState(chapterId: chapter, offset: _offset(),
      fontSize: _fontSize, lineHeight: _lineHeight, background: _background,
      font: _font, showComments: _showComments, bookmarks: Map.of(_bookmarks));
    _writes = _writes.then((_) => callback(snapshot)).then<void>((_) {
      if (mounted && _saveError != null) setState(() => _saveError = null);
    }, onError: (Object error, StackTrace stack) {
      if (mounted) setState(() => _saveError = '阅读进度保存失败：$error');
    });
    return _writes;
  }

  void _scheduleSave() {
    if (widget.onSave == null) return;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 400), () {
      unawaited(_saveNow());
    });
  }

  void _selectChapter(String chapter, {double? offset}) {
    if (!widget.body.chapters.containsKey(chapter)) return;
    _saveTimer?.cancel();
    setState(() {
      _chapterId = chapter;
      _initialOffset = offset ?? 0;
      if (offset != null) {
        final old = _controllers.remove(chapter);
        if (old != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
        }
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final controller = _controllers[chapter];
      if (offset != null && controller != null && controller.hasClients) {
        controller.jumpTo(offset.clamp(0.0, controller.position.maxScrollExtent).toDouble());
      }
      _scheduleSave();
    });
  }

  Future<void> _showBookmarks() async {
    final selected = await chooseBookAction(context, '章节书签', [
      for (final id in _bookmarks.keys.where(widget.body.chapters.containsKey))
        BookAction(id, _chapterTitle(id), 'bookmark'),
    ], empty:'暂无书签');
    if (!mounted || selected == null) return;
    _selectChapter(selected, offset: _bookmarks[selected]);
  }

  void _refresh() {
    _index = ReaderReviewIndex(bookId: widget.body.bookId,
        chapters: widget.body.chapters, reviews: widget.reviews);
    if (!widget.body.chapters.containsKey(_chapterId)) {
      _chapterId = widget.body.chapters.keys.firstOrNull;
    }
  }

  @override
  void didUpdateWidget(covariant ParagraphReaderScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.body.bookId != widget.body.bookId) {
      // Detach the old list before disposing its controller.
      final oldControllers = _controllers.values.toList();
      _controllers.clear();
      _scrollBucket = PageStorageBucket();
      _chapterId = null;
      _initialOffset = 0;
      _bookmarks.clear();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        for (final controller in oldControllers) { controller.dispose(); }
      });
    }
    _refresh();
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    for (final controller in _controllers.values) { controller.dispose(); }
    super.dispose();
  }

  String _chapterTitle(String id) {
    final title = widget.body.titles[id];
    return title == null || title.trim().isEmpty ? id : title;
  }

  Widget _entry(String label, VoidCallback onPressed) => TextButton(
    style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
    onPressed: onPressed,
    child: Text(label),
  );

  Future<void> _showReviews(String title, List<Review> reviews,
      {List<String>? reasons}) async {
    final panel = _ReviewPanel(title: title, reviews: reviews, reasons: reasons);
    if (MediaQuery.sizeOf(context).width >= 720) {
      await showDialog<void>(context: context, builder: (_) => Dialog(
        child: SizedBox(width: 640,
          height: MediaQuery.sizeOf(context).height * .8, child: panel),
      ));
    } else {
      await showModalBottomSheet<void>(context: context,
        isScrollControlled: true, useSafeArea: true,
        builder: (_) => FractionallySizedBox(heightFactor: .8, child: panel));
    }
  }

  @override
  Widget build(BuildContext context) {
    final body = widget.body;
    final id = _chapterId;
    final paragraphs = body.chapters[id] ?? const <String>[];
    final chapterReviews = _index.chapter[id] ?? const <Review>[];
    final colors = Theme.of(context).colorScheme;
    final background = _background == 'paper' ? const Color(0xFFF6EFDB) : _background == 'dark' ? const Color(0xFF202124) : colors.surface;
    final foreground = _background == 'paper' ? const Color(0xFF463D2F) : _background == 'dark' ? const Color(0xFFE7E3DE) : colors.onSurface;
    final style = Theme.of(context).textTheme.bodyLarge!.copyWith(
      fontSize: _fontSize, height: _lineHeight,
      color: foreground,
      fontFamily: _font == 'system' ? null : _font,
    );
    return PopScope(
      onPopInvokedWithResult: (didPop, result) { if (didPop) unawaited(_saveNow()); },
      child: Scaffold(
      backgroundColor: background,
      appBar: _immersive ? null : BookPageBar(body.title?.trim().isNotEmpty == true
          ? body.title! : '段评阅读', actions: [
        IconButton(tooltip: '字号与行高', constraints: const BoxConstraints(
          minWidth: 48, minHeight: 48),
          onPressed: () => setState(() => _settings = !_settings),
          icon: const Icon(Icons.text_fields)),
        IconButton(tooltip: '书签列表', onPressed: _showBookmarks, icon: const Icon(Icons.bookmarks_outlined)),
        if (id != null) IconButton(tooltip: _bookmarks.containsKey(id) ? '移除本章书签' : '添加本章书签',
          onPressed: () {
            setState(() {
              if (_bookmarks.containsKey(id)) { _bookmarks.remove(id); } else { _bookmarks[id] = _offset(); }
            });
            unawaited(_saveNow());
          }, icon: Icon(_bookmarks.containsKey(id) ? Icons.bookmark : Icons.bookmark_border)),
        IconButton(tooltip: '沉浸阅读', onPressed: () => setState(() => _immersive = true), icon: const Icon(Icons.fullscreen)),
      ]),
      body: PageStorage(bucket: _scrollBucket,
        child: SafeArea(child: Column(children: [
        // A bounded, scrollable toolbar also works with large accessibility text.
        if (_saveError != null) Text(_saveError!, style: TextStyle(color: colors.error)),
        if (_immersive) Align(alignment: Alignment.centerRight, child: IconButton(
          tooltip: '退出沉浸阅读', icon: const Icon(Icons.fullscreen_exit),
          onPressed: () => setState(() => _immersive = false))),
        if (!_immersive) ConstrainedBox(constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .38),
          child: SingleChildScrollView(child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (id != null) Semantics(label: '选择阅读章节', child:
                Theme.of(context).platform == TargetPlatform.iOS
                ? ListTile(contentPadding:EdgeInsets.zero, title:Text(_chapterTitle(id)),
                    trailing:const Icon(Icons.chevron_right), onTap:() async {
                      final chosen = await chooseBookAction(context, '选择阅读章节', [
                        for(final key in body.chapters.keys)
                          BookAction(key,_chapterTitle(key),key==id?'book.fill':'book',
                            detail:key==id?'当前章节':''),
                      ]);
                      if(mounted && chosen!=null && chosen!=_chapterId &&
                          widget.body.chapters.containsKey(chosen)) {
                        _selectChapter(chosen);
                      }
                    })
                : DropdownButton<String>(value: id, isExpanded: true,
                  itemHeight: null,
                  items: body.chapters.keys.map((key) => DropdownMenuItem(
                    value: key, child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48),
                      child: Align(alignment: Alignment.centerLeft,
                        child: Text(_chapterTitle(key))),
                    ),
                  )).toList(),
                  onChanged: (value) {
                    if (value != null) _selectChapter(value);
                  },
                )),
              Wrap(spacing: 8, children: [
                _entry('书评 ${_index.book.length}',
                    () => _showReviews('书评', _index.book)),
                _entry('章评 ${chapterReviews.length}',
                    () => _showReviews('章评 · ${id == null ? '' : _chapterTitle(id)}', chapterReviews)),
                _entry('未定位 ${_index.unlocated.length}', () => _showReviews(
                  '未定位评论', _index.unlocated.map((e) => e.review).toList(),
                  reasons: _index.unlocated.map((e) => e.reason).toList())),
              ]),
              if (_settings) ...[
                Text('字号 ${_fontSize.round()}'),
                Slider(value: _fontSize, min: 14, max: 32, divisions: 18,
                  label: '字号 ${_fontSize.round()}',
                  semanticFormatterCallback: (v) => '字号 ${v.round()}',
                  onChanged: (v) { setState(() => _fontSize = v); _scheduleSave(); }),
                Text('行高 ${_lineHeight.toStringAsFixed(1)}'),
                Slider(value: _lineHeight, min: 1.2, max: 2.4, divisions: 12,
                  label: '行高 ${_lineHeight.toStringAsFixed(1)}',
                  semanticFormatterCallback: (v) => '行高 ${v.toStringAsFixed(1)}',
                  onChanged: (v) { setState(() => _lineHeight = v); _scheduleSave(); }),
                Wrap(spacing: 8, children: [
                  for (final entry in const {'system':'系统','paper':'纸张','dark':'夜间'}.entries)
                    ChoiceChip(label: Text(entry.value), selected: _background == entry.key,
                      onSelected: (_) { setState(() => _background = entry.key); _scheduleSave(); }),
                ]),
                Wrap(spacing: 8, children: [
                  for (final entry in const {'system':'默认字体','serif':'衬线','sans-serif':'无衬线'}.entries)
                    ChoiceChip(label: Text(entry.value), selected: _font == entry.key,
                      onSelected: (_) { setState(() => _font = entry.key); _scheduleSave(); }),
                ]),
                SwitchListTile(title: const Text('显示段评'), value: _showComments,
                  onChanged: (value) { setState(() => _showComments = value); _scheduleSave(); }),
                if (widget.onSave != null) TextButton(onPressed: _saveNow, child: const Text('立即保存进度')),
              ],
            ]),
          )),
        ),
        const Divider(height: 1),
        Expanded(child: id == null || paragraphs.isEmpty
          ? const Center(child: Text('本章暂无正文'))
          : NotificationListener<ScrollEndNotification>(
              onNotification: (notification) { _scheduleSave(); return false; },
              child: ListView.builder(
              key: PageStorageKey((body.bookId, id)),
              controller: _controllers.putIfAbsent(id,
                  () => ScrollController(initialScrollOffset: _initialOffset)),
              padding: EdgeInsets.symmetric(vertical: 20, horizontal: MediaQuery.sizeOf(context).width > 760 ? (MediaQuery.sizeOf(context).width - 720) / 2 : 20),
              itemCount: paragraphs.length,
              itemBuilder: (context, i) {
                final reviews = _index.reviewsAt(id, i);
                final label = '第 ${i + 1} 段，${reviews.length} 条评论';
                return Padding(padding: const EdgeInsets.only(bottom: 16),
                  child: Text.rich(TextSpan(children: [
                    TextSpan(text: paragraphs[i]),
                    if (_showComments && reviews.isNotEmpty)
                    WidgetSpan(alignment: PlaceholderAlignment.middle,
                      child: Semantics(button: true, label: label,
                        onTap: () => _showReviews('第 ${i + 1} 段评论', reviews),
                        excludeSemantics: true,
                        child: Tooltip(message: label, child: TextButton(
                          style: TextButton.styleFrom(
                            minimumSize: const Size(44, 44),
                            visualDensity: VisualDensity.standard,
                            tapTargetSize: MaterialTapTargetSize.padded,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          onPressed: () => _showReviews(
                            '第 ${i + 1} 段评论', reviews),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            const Icon(Icons.chat_bubble_outline, size: 16),
                            const SizedBox(width: 4), Text('${reviews.length}'),
                          ]),
                        )),
                      )),
                  ]), style: style),
                );
              },
            ))),
      ]))),
    ));
  }
}

class _ReviewPanel extends StatelessWidget {
  final String title;
  final List<Review> reviews;
  final List<String>? reasons;
  const _ReviewPanel({required this.title, required this.reviews, this.reasons});

  String _provided(String? value, String missing) =>
      value == null || value.trim().isEmpty ? missing : value;

  @override
  Widget build(BuildContext context) => SafeArea(child: Column(children: [
    Padding(padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      child: Row(children: [
        Expanded(child: Semantics(header: true,
          child: Text('$title（${reviews.length}）', maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleMedium))),
        IconButton(tooltip: '关闭评论，返回正文',
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.close)),
      ])),
    const Divider(height: 1),
    Expanded(child: reviews.isEmpty
      ? const Center(child: Text('暂无评论'))
      : ListView.separated(
          key: const ValueKey('reader-review-panel-list'),
          padding: const EdgeInsets.all(16),
          itemCount: reviews.length,
          separatorBuilder: (_, index) => const Divider(height: 24),
          itemBuilder: (context, i) {
            final r = reviews[i];
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (reasons != null) ...[
                Text('未定位：${reasons![i]}',
                    style: Theme.of(context).textTheme.labelLarge),
                if (r.chapterId != null) Text('章节 ID：${r.chapterId}'),
                const SizedBox(height: 8),
              ],
              Text(_provided(r.nickname, '昵称未提供'),
                  style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 8),
              SelectableText(_provided(r.body, '评论正文未提供')),
              if (r.likes != null) ...[
                const SizedBox(height: 8),
                Text('点赞 ${r.likes}', semanticsLabel: '${r.likes} 个赞'),
              ],
            ]);
          },
        )),
  ]));
}
