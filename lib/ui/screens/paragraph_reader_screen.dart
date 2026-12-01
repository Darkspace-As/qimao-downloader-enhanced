import 'package:flutter/material.dart';

import '../../enhanced/reviews/reader_review_index.dart';
import '../../enhanced/reviews/review.dart';
import 'review_tools_body.dart';

/// Functional reader, not a pixel reproduction of a reference screenshot.
class ParagraphReaderScreen extends StatefulWidget {
  final ReviewToolsBody body;
  final List<Review> reviews;

  const ParagraphReaderScreen({super.key, required this.body, required this.reviews});

  @override
  State<ParagraphReaderScreen> createState() => _ParagraphReaderScreenState();
}

class _ParagraphReaderScreenState extends State<ParagraphReaderScreen> {
  late ReaderReviewIndex _index;
  String? _chapterId;
  final Map<String, ScrollController> _controllers = {};
  double _fontSize = 20;
  double _lineHeight = 1.7;
  bool _settings = false;
  PageStorageBucket _scrollBucket = PageStorageBucket();

  @override
  void initState() {
    super.initState();
    _refresh();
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
      WidgetsBinding.instance.addPostFrameCallback((_) {
        for (final controller in oldControllers) { controller.dispose(); }
      });
    }
    _refresh();
  }

  @override
  void dispose() {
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
    final style = Theme.of(context).textTheme.bodyLarge!.copyWith(
      fontSize: _fontSize, height: _lineHeight,
      color: Theme.of(context).colorScheme.onSurface,
    );
    return Scaffold(
      appBar: AppBar(title: Text(body.title?.trim().isNotEmpty == true
          ? body.title! : '段评阅读'), actions: [
        IconButton(tooltip: '字号与行高', constraints: const BoxConstraints(
          minWidth: 48, minHeight: 48),
          onPressed: () => setState(() => _settings = !_settings),
          icon: const Icon(Icons.text_fields)),
      ]),
      body: PageStorage(bucket: _scrollBucket,
        child: SafeArea(child: Column(children: [
        // A bounded, scrollable toolbar also works with large accessibility text.
        ConstrainedBox(constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .38),
          child: SingleChildScrollView(child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (id != null) Semantics(label: '选择阅读章节', child:
                DropdownButton<String>(value: id, isExpanded: true,
                  itemHeight: null,
                  items: body.chapters.keys.map((key) => DropdownMenuItem(
                    value: key, child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48),
                      child: Align(alignment: Alignment.centerLeft,
                        child: Text(_chapterTitle(key))),
                    ),
                  )).toList(),
                  onChanged: (value) {
                    if (value != null) setState(() => _chapterId = value);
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
                  onChanged: (v) => setState(() => _fontSize = v)),
                Text('行高 ${_lineHeight.toStringAsFixed(1)}'),
                Slider(value: _lineHeight, min: 1.2, max: 2.4, divisions: 12,
                  label: '行高 ${_lineHeight.toStringAsFixed(1)}',
                  semanticFormatterCallback: (v) => '行高 ${v.toStringAsFixed(1)}',
                  onChanged: (v) => setState(() => _lineHeight = v)),
              ],
            ]),
          )),
        ),
        const Divider(height: 1),
        Expanded(child: id == null || paragraphs.isEmpty
          ? const Center(child: Text('本章暂无正文'))
          : ListView.builder(
              key: PageStorageKey((body.bookId, id)),
              controller: _controllers.putIfAbsent(id,
                  () => ScrollController()),
              padding: const EdgeInsets.all(20),
              itemCount: paragraphs.length,
              itemBuilder: (context, i) {
                final reviews = _index.reviewsAt(id, i);
                final label = '第 ${i + 1} 段，${reviews.length} 条评论';
                return Padding(padding: const EdgeInsets.only(bottom: 16),
                  child: Text.rich(TextSpan(children: [
                    TextSpan(text: paragraphs[i]),
                    if (reviews.isNotEmpty)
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
            )),
      ]))),
    );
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
