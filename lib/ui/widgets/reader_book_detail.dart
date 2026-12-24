import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../models/book.dart';
import '../../enhanced/download/download_settings.dart';
import '../../providers/book_provider.dart';
import '../../providers/reader_tasks.dart';
import '../../enhanced/download/fanqie_service_client.dart';
import '../../enhanced/reviews/review.dart';
import '../screens/book_review_preview_screen.dart';
import '../screens/download_center_screen.dart';
import '../screens/qimao_evaluation_screen.dart';
import '../screens/account_screen.dart';

final previewLimitProvider = FutureProvider<int>(
  (ref) async => (await DownloadSettings.load()).bookReviewLimit,
);

class ReaderBookDetail extends ConsumerStatefulWidget {
  const ReaderBookDetail({super.key, required this.book, required this.site});
  final Book book;
  final ReaderSite site;
  @override
  ConsumerState<ReaderBookDetail> createState() => _ReaderBookDetailState();
}

class _ReaderBookDetailState extends ConsumerState<ReaderBookDetail> {
  Book get book => widget.book;
  bool get q => widget.site == ReaderSite.qimao;
  bool _glass = false, _loading = false, _failed = false, _starting = false;
  FanqieBookReviewResult? _preview;
  int _generation = 0;
  @override
  void initState() {
    super.initState();
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) _probe();
    if (!q) {
      ref.listenManual(reviewConsentProvider, (before, after) {
        if (after.asData?.value == true) {
          if (before?.asData?.value != true) _load();
        } else if (before?.asData?.value == true) {
          setState(() {
            _generation++;
            _preview = null;
            _loading = false;
            _failed = false;
          });
        }
      }, fireImmediately: true);
    }
  }

  Future<void> _probe() async {
    try {
      final glass = await const MethodChannel(
        'maofan/glass',
      ).invokeMethod<bool>('supported');
      if (mounted && glass == true) setState(() => _glass = true);
    } catch (_) {
      /* No registered native bars. */
    }
  }

  Future<void> _load() async {
    final generation = ++_generation;
    final client = ref.read(fanqieContentProvider);
    if (client == null) return;
    try {
      if (!await ref.read(reviewConsentProvider.future) ||
          !mounted ||
          generation != _generation) {
        return;
      }
      setState(() {
        _failed = false;
        _loading = true;
      });
      final limit = await ref.refresh(previewLimitProvider.future);
      bool cancelled() =>
          !mounted ||
          generation != _generation ||
          ref.read(reviewConsentProvider).asData?.value != true;
      if (cancelled()) return;
      final result = await client.previewBookReviews(
        book.bookId,
        limit,
        cancelled: cancelled,
      );
      if (mounted &&
          generation == _generation &&
          ref.read(reviewConsentProvider).asData?.value == true) {
        setState(() => _preview = result);
      }
    } catch (_) {
      if (mounted && generation == _generation) setState(() => _failed = true);
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _go(Widget screen) => Navigator.of(
    context,
  ).push<void>(MaterialPageRoute(builder: (_) => screen));
  Future<void> _start(ReaderAction action) async {
    if (_starting) return;
    _starting = true;
    try {
      await ref
          .read(readerTasksProvider.notifier)
          .enqueue(widget.site, book, action);
      if (mounted) await _go(const DownloadCenterScreen());
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('未能创建任务，请检查存储空间或稍后重试')));
      }
    } finally {
      _starting = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final id = book.bookId;
    final theme = Theme.of(context), colors = theme.colorScheme;
    final consent = ref.watch(reviewConsentProvider).asData?.value == true;
    final session = q ? ref.watch(qimaoReviewSessionsProvider)[id] : null;
    final observed = session?.bookReviews;
    final task = q
        ? ref.watch(qimaoTaskReviewsProvider)[id]?.reviews
        : ref.watch(fanqieRecentProvider)[id];
    final fields = {
      if (q) ...?ref.watch(qimaoEvaluationCacheProvider)[id],
      ...?observed?.evaluation.fields,
    };
    final score = fields['评分'] ?? book.scoreText;
    final people = fields['评价人数'] ?? book.evaluationCount;
    final total = observed?.evaluation.commentCount ?? _preview?.reportedTotal;
    final client = ref.watch(fanqieContentProvider);
    final fetched =
        observed?.inSourceOrder ?? _preview?.rows.map(Review.fromJson).toList();
    final reviews = consent
        ? fetched ??
              task?.where((r) => r.type == ReviewType.book).toList() ??
              <Review>[]
        : <Review>[];
    final status = !consent
        ? '评论自动加载已关闭'
        : q
        ? ref.watch(autoReviewStatusProvider)[id] ??
              observed?.warning ??
              (reviews.isNotEmpty
                  ? '已载入 ${reviews.length} 条评价'
                  : observed == null
                  ? '暂未取得读者评价'
                  : '暂无书评')
        : client == null
        ? '来源暂未提供获准的书评'
        : _failed
        ? '暂时无法加载书评'
        : _preview?.statusLabel ?? '正在读取评价';
    final other = consent
        ? task ?? session?.toDownload(book).reviews ?? <Review>[]
        : <Review>[];
    final chapters = other.where((r) => r.type == ReviewType.chapter).toList();
    final notes = other.where((r) => r.type == ReviewType.paragraph).toList();
    void action(String name) {
      switch (name) {
        case 'back':
          Navigator.of(context).maybePop();
          return;
        case 'catalog':
          _go(_Catalog(book));
          return;
        case 'tasks':
          _go(const DownloadCenterScreen());
          return;
        case 'reviews':
          _go(
            BookReviewPreviewScreen(
              title: book.title,
              source: widget.site.label,
              rows: reviews,
              status: status,
              target: observed?.target ?? _preview?.requested,
              pages: observed?.pagesRead ?? _preview?.pages,
              received: observed?.received ?? _preview?.received,
              rejected: observed?.skippedRows ?? _preview?.rejected,
              duplicates: _preview?.duplicates,
              reportedTotal: total,
            ),
          );
          return;
        default:
          if (!kIsWeb) _start(ReaderAction.values.byName(name));
      }
    }

    final size = MediaQuery.sizeOf(context);
    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    final wide = size.width >= 780 * scale && size.height >= 500;
    final glass =
        _glass &&
        !MediaQuery.highContrastOf(context) &&
        !MediaQuery.boldTextOf(context) &&
        scale <= 1.18 &&
        size.width >= 350 &&
        size.height >= 460;
    final inset = ((size.width - 850) / 2).clamp(16.0, double.infinity);
    final header = _header(theme, score, people, wide);
    Widget section(String title, List<Widget> children) => Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              title,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 10),
            ...children,
          ],
        ),
      ),
    );
    Widget comments(String label, List<Review> rows, String empty) => ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(label),
      subtitle: Text(rows.isEmpty ? empty : '已载入 ${rows.length} 条'),
      trailing: rows.isEmpty ? null : const Icon(Icons.chevron_right),
      onTap: rows.isEmpty ? null : () => _go(_Notes(label, book, rows)),
    );
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!wide) header,
        if (!q && client == null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              '当前可浏览番茄公开资料与目录。正文与评论下载暂未获得授权。',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
        if (book.intro.isNotEmpty) ...[
          section('作品简介', [
            SelectableText(
              book.intro,
              style: theme.textTheme.bodyLarge?.copyWith(height: 1.65),
            ),
          ]),
          const SizedBox(height: 14),
        ],
        Card(
          child: ListTile(
            leading: const Icon(Icons.format_list_bulleted_rounded),
            title: const Text('完整目录'),
            subtitle: Text(
              book.catalog.isEmpty
                  ? '暂无章节'
                  : '共 ${book.catalog.length} 章 · ${book.catalog.last.title}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => action('catalog'),
          ),
        ),
        const SizedBox(height: 14),
        section('读者书评', [
          if (_loading) const LinearProgressIndicator(),
          Text(
            [if (total != null) '来源报告 $total 条', status].join(' · '),
            style: theme.textTheme.bodySmall,
          ),
          if (!consent)
            TextButton(
              onPressed: () => _go(const AccountScreen()),
              child: const Text('管理评论访问权限'),
            ),
          if (_failed) TextButton(onPressed: _load, child: const Text('重试加载')),
          for (final row in reviews.take(2)) _ReviewTile(row),
          if (reviews.isNotEmpty)
            TextButton(
              onPressed: () => action('reviews'),
              child: Text('查看全部已载入书评（${reviews.length}）'),
            ),
          if (q && task != null && consent)
            TextButton(
              onPressed: () => _go(QimaoEvaluationScreen(book: book)),
              child: const Text('查看本次收录'),
            ),
          const Divider(),
          comments('章节评论', chapters, '来源未提供独立章评'),
          comments(
            '段落评论',
            notes,
            !q && client?.paragraphSource == null ? '来源暂未提供获准的段评' : '暂无已匹配的段评',
          ),
        ]),
        if (!kIsWeb && size.height < 460) ...[
          const SizedBox(height: 16),
          _actions(action),
        ],
      ],
    );
    final content = ListView(
      padding: EdgeInsets.fromLTRB(
        inset,
        glass ? 72 : 12,
        inset,
        glass ? 100 : 24,
      ),
      children: [
        if (wide)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 254, child: header),
              const SizedBox(width: 24),
              Expanded(child: body),
            ],
          )
        else
          body,
      ],
    );
    return Scaffold(
      appBar: glass
          ? null
          : AppBar(
              title: Text('${widget.site.label}小说', maxLines: 1),
              actions: [
                PopupMenuButton<String>(
                  onSelected: action,
                  itemBuilder: (_) => [
                    const PopupMenuItem(value: 'catalog', child: Text('完整目录')),
                    const PopupMenuItem(value: 'reviews', child: Text('浏览书评')),
                    if (!kIsWeb)
                      const PopupMenuItem(value: 'txt', child: Text('下载 TXT')),
                    const PopupMenuItem(value: 'tasks', child: Text('任务管理')),
                  ],
                ),
              ],
            ),
      body: SafeArea(
        child: !glass
            ? content
            : Stack(
                children: [
                  Positioned.fill(child: content),
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    height: 56,
                    child: _Bar(true, '${widget.site.label}小说', action),
                  ),
                  Positioned(
                    bottom: 0,
                    left: 0,
                    right: 0,
                    height: 68,
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 570),
                        child: _Bar(false, '', action),
                      ),
                    ),
                  ),
                ],
              ),
      ),
      bottomNavigationBar: glass || kIsWeb || size.height < 460
          ? null
          : SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: _actions(action),
              ),
            ),
    );
  }

  Widget _actions(ValueChanged<String> action) {
    const padding = EdgeInsets.symmetric(horizontal: 12, vertical: 10);
    final secondary = OutlinedButton.styleFrom(padding: padding);
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 8,
      runSpacing: 6,
      children: [
        FilledButton.icon(
          style: FilledButton.styleFrom(padding: padding),
          onPressed: () => action('epub'),
          icon: const Icon(Icons.download_rounded),
          label: const Text('整本 EPUB'),
        ),
        OutlinedButton(
          style: secondary,
          onPressed: () => action('bookReviews'),
          child: const Text('下载书评'),
        ),
        OutlinedButton(
          style: secondary,
          onPressed: () => action('notes'),
          child: const Text('下载段评'),
        ),
      ],
    );
  }

  Widget _header(ThemeData theme, String? score, String? people, bool wide) {
    final tags = {
      if (book.category != null) book.category!,
      ...book.tags.split(RegExp(r'[,，、|/]+')).map((v) => v.trim()),
    }..remove('');
    final uri = Uri.tryParse(book.imgUrl);
    final placeholder = ColoredBox(
      color: theme.colorScheme.primaryContainer,
      child: Icon(
        Icons.auto_stories_outlined,
        size: 40,
        color: theme.colorScheme.onPrimaryContainer,
      ),
    );
    final cover = Semantics(
      label: '${book.title}封面',
      image: true,
      child: Container(
        width: wide ? 154 : 100,
        height: wide ? 214 : 140,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          boxShadow: const [
            BoxShadow(
              blurRadius: 12,
              offset: Offset(0, 5),
              color: Color(0x24000000),
            ),
          ],
        ),
        child:
            uri?.scheme == 'https' &&
                uri!.host.isNotEmpty &&
                uri.userInfo.isEmpty
            ? Image.network(
                book.imgUrl,
                excludeFromSemantics: true,
                cacheWidth: 384,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => placeholder,
              )
            : placeholder,
      ),
    );
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          book.title,
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        Text(book.author, style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        Text(
          [
            '${widget.site.label}小说',
            ?book.publicationStatus,
            ?book.publishedDate,
          ].join(' · '),
        ),
        if (score != null || people != null) ...[
          const SizedBox(height: 8),
          Text(
            [
              if (score != null) '★ $score',
              if (people != null)
                people.endsWith('评价') ? people : '$people 人评价',
            ].join('  '),
            style: theme.textTheme.titleMedium?.copyWith(
              color: theme.colorScheme.primary,
            ),
          ),
        ],
        Text(
          [
            if (book.wordsNum > 0) '${book.wordsNum} 字',
            '${book.catalog.length} 章',
          ].join('  ·  '),
        ),
      ],
    );
    final stack =
        wide ||
        MediaQuery.sizeOf(context).width < 350 ||
        MediaQuery.textScalerOf(context).scale(16) > 21;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (stack) ...[
            Center(child: cover),
            const SizedBox(height: 18),
            info,
          ] else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                cover,
                const SizedBox(width: 18),
                Expanded(child: info),
              ],
            ),
          if (tags.isNotEmpty) ...[
            const SizedBox(height: 14),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final t in tags)
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: theme.colorScheme.secondaryContainer,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 5,
                      ),
                      child: Text(
                        t,
                        style: TextStyle(
                          color: theme.colorScheme.onSecondaryContainer,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

// UIKit's prominent action uses a light label even in dark mode. The
// platform composites a highlight on top, so reserve additional contrast.
Color bookActionTint(Color primary) {
  const black = Color(0xff000000);
  for (var step = 0; step < 20; step++) {
    final tint = Color.lerp(primary, black, step / 20)!;
    if (tint.computeLuminance() <= .11) return tint;
  }
  return black;
}

class _Bar extends StatefulWidget {
  const _Bar(this.top, this.title, this.action);
  final bool top;
  final String title;
  final ValueChanged<String> action;
  @override
  State<_Bar> createState() => _BarState();
}

class _BarState extends State<_Bar> {
  MethodChannel? channel;
  @override
  void dispose() {
    channel?.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return UiKitView(
      key: ValueKey((theme.brightness, theme.colorScheme.primary)),
      viewType: 'maofan/book-bar',
      creationParamsCodec: const StandardMessageCodec(),
      creationParams: {
        'top': widget.top,
        'title': widget.title,
        'dark': theme.brightness == Brightness.dark,
        'accent':
            (widget.top
                    ? theme.colorScheme.primary
                    : bookActionTint(theme.colorScheme.primary))
                .toARGB32(),
      },
      onPlatformViewCreated: (id) {
        if (!mounted) return;
        channel?.setMethodCallHandler(null);
        channel = MethodChannel('maofan/book-bar/$id')
          ..setMethodCallHandler((call) async {
            if (mounted &&
                call.method == 'action' &&
                call.arguments is String) {
              widget.action(call.arguments);
            }
          });
      },
    );
  }
}

class _Catalog extends StatefulWidget {
  const _Catalog(this.book);
  final Book book;
  @override
  State<_Catalog> createState() => _CatalogState();
}

class _CatalogState extends State<_Catalog> {
  String query = '';
  @override
  Widget build(BuildContext context) {
    final list = widget.book.catalog
        .where(
          (c) =>
              query.isEmpty ||
              c.title.contains(query) ||
              '${c.sort}' == query ||
              (c.volume?.contains(query) ?? false),
        )
        .toList();
    return Scaffold(
      appBar: AppBar(title: Text('完整目录 · ${widget.book.catalog.length} 章')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: TextField(
                    onChanged: (v) => setState(() => query = v.trim()),
                    decoration: const InputDecoration(
                      hintText: '搜索章名、卷名或序号',
                      prefixIcon: Icon(Icons.search),
                    ),
                  ),
                ),
                Expanded(
                  child: list.isEmpty
                      ? const Center(child: Text('没有匹配的章节'))
                      : ListView.builder(
                          itemCount: list.length,
                          itemBuilder: (_, i) {
                            final c = list[i];
                            return ListTile(
                              leading: Text('${c.sort}'),
                              title: Text(c.title),
                              subtitle: c.volume == null
                                  ? null
                                  : Text(c.volume!),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ReviewTile extends StatefulWidget {
  const _ReviewTile(this.row);
  final Review row;
  @override
  State<_ReviewTile> createState() => _ReviewTileState();
}

class _ReviewTileState extends State<_ReviewTile> {
  bool open = false;
  @override
  Widget build(BuildContext context) {
    final r = widget.row;
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            [
              r.nickname ?? '匿名读者',
              if (r.rating != null) r.evaluationLabel,
              if (r.likes != null) '${r.likes} 赞',
            ].join(' · '),
            style: Theme.of(context).textTheme.labelLarge,
          ),
          if (r.body?.isNotEmpty == true) ...[
            Text(
              r.body!,
              maxLines: open ? null : 3,
              overflow: open ? null : TextOverflow.ellipsis,
            ),
            if (r.body!.length > 36 || r.body!.contains('\n'))
              TextButton(
                onPressed: () => setState(() => open = !open),
                child: Text(open ? '收起' : '展开全文'),
              ),
          ],
        ],
      ),
    );
  }
}

class _Notes extends StatelessWidget {
  const _Notes(this.name, this.book, this.rows);
  final String name;
  final Book book;
  final List<Review> rows;
  @override
  Widget build(BuildContext context) {
    final chapters = {for (final c in book.catalog) c.id: c.title};
    return Scaffold(
      appBar: AppBar(title: Text(name)),
      body: SafeArea(
        child: ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: rows.length,
          itemBuilder: (_, i) {
            final r = rows[i];
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        chapters[r.chapterId] ?? '章节未匹配',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      if (r.anchor != null) Text('「${r.anchor!.text}」'),
                      _ReviewTile(r),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
