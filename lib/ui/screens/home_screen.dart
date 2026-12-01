// SSLA v1.0 or later; non-commercial. Updated 2026-12-01.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../globals.dart';
import '../../enhanced/download/download_epub.dart';
import '../../enhanced/download/download_settings.dart';
import '../widgets/download_epub_dialog.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import '../../providers/book_provider.dart';
import '../../providers/search_provider.dart';
import '../../providers/theme_provider.dart';
import '../widgets/book_detail_view.dart';
import '../widgets/search_result_view.dart';
import '../widgets/status_bar.dart';
import 'enhanced_export_screen.dart';
import 'review_tools_screen.dart';
import 'offline_task_panel.dart';
import 'library_screen.dart';

String? _parseBookIdInput(String input) {
  if (RegExp(r'^\d+$').hasMatch(input)) return input;
  final uri = Uri.tryParse(input);
  if (uri == null || !['http', 'https'].contains(uri.scheme)) return null;
  final pattern = switch (uri.host.toLowerCase()) {
    'www.qimao.com' => RegExp(r'^/shuku/(\d+)/?$'),
    'app-share.wtzw.com' => RegExp(r'^/article-detail/(\d+)/?$'),
    _ => null,
  };
  return pattern?.firstMatch(uri.path)?.group(1);
}

const _labels = ['发现', '工作台', '任务', '设置'];
const _icons = [
  Icons.explore_outlined, Icons.library_books_outlined,
  Icons.task_alt_outlined, Icons.settings_outlined,
];
const _selectedIcons = [
  Icons.explore, Icons.library_books, Icons.task_alt, Icons.settings,
];

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  final searchController = TextEditingController();
  final _detailKey = GlobalKey();
  int _page = 0;

  @override
  void dispose() {
    searchController.dispose();
    super.dispose();
  }

  void _select(int index) {
    if (!kIsWeb && index == 2 && _page != 2) {
      _history = ref.read(downloadHistoryLoaderProvider)();
    }
    FocusScope.of(context).unfocus();
    setState(() => _page = index);
  }

  void _performSearch() {
    final input = searchController.text.trim();
    if (input.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text('请输入小说ID、链接或关键词'),
      ));
      return;
    }
    FocusScope.of(context).unfocus();
    final id = _parseBookIdInput(input);
    if (id != null) {
      searchController.text = id;
      ref.read(searchKeywordProvider.notifier).state = '';
      ref.read(searchProvider.notifier).clearSearch();
      ref.read(selectedBookIdProvider.notifier).state = id;
      ref.read(bookProvider.notifier).fetchBook(id);
    } else {
      ref.read(searchKeywordProvider.notifier).state = input;
      ref.read(searchProvider.notifier).searchBooks(input);
    }
  }

  void _openExport() => Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => const EnhancedExportScreen()),
  );

  void _openReviews() => Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => const ReviewToolsScreen()),
  );

  Widget _searchField() => TextField(
    controller: searchController,
    textInputAction: TextInputAction.search,
    onSubmitted: (_) => _performSearch(),
    decoration: InputDecoration(
      labelText: '搜索',
      hintText: '输入小说ID、链接或关键词',
      prefixIcon: const Icon(Icons.search),
      suffixIcon: IconButton(
        tooltip: '开始搜索',
        onPressed: _performSearch,
        icon: const Icon(Icons.arrow_forward),
      ),
    ),
  );

  Widget _discover() {
    final state = ref.watch(searchProvider);
    final keyword = ref.watch(searchKeywordProvider);
    final hasResults = state.isLoading || state.error != null ||
        state.searchResults.isNotEmpty || keyword.isNotEmpty;
    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('发现下一本书', style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 8),
        const Text('搜索书籍，选择 EPUB 排版与评论配置后下载。'),
        const SizedBox(height: 20),
        _searchField(),
      ],
    );
    return LayoutBuilder(builder: (context, constraints) {
      if (constraints.maxWidth >= 720) {
        return Padding(
          padding: const EdgeInsets.all(24),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: Column(children: [
              header,
              const SizedBox(height: 16),
              const Expanded(child: Card(child: SearchResultView())),
            ])),
            const SizedBox(width: 20),
            Expanded(flex: 2, child: SingleChildScrollView(
              child: Card(child: Padding(
                padding: const EdgeInsets.all(16),
                child: BookDetailView(key: _detailKey),
              )),
            )),
          ]),
        );
      }
      return ListView(
        padding: const EdgeInsets.all(20),
        children: [
          header,
          if (hasResults) ...[
            const SizedBox(height: 16),
            SizedBox(height: 300, child: Card(child: SearchResultView(
              onResultSelected: () {
                final detail = _detailKey.currentContext;
                if (detail != null) {
                  Scrollable.ensureVisible(detail, duration: const Duration(milliseconds: 250));
                }
              },
            ))),
          ],
          const SizedBox(height: 20),
          Card(child: Padding(
            padding: const EdgeInsets.all(12),
            child: BookDetailView(key: _detailKey),
          )),
        ],
      );
    });
  }

  Widget _workspace() => ListView(
    padding: const EdgeInsets.all(24),
    children: [
      const _SectionHeading(title: '辅助工具', subtitle: '可选的本地资料整理，不是下载必经流程'),
      _ToolCard(icon: Icons.menu_book_outlined, title: '高级离线导出',
        subtitle: 'TXT / EPUB3 · 排版 · 封面', onTap: _openExport),
      const SizedBox(height: 12),
      _ToolCard(icon: Icons.comment_outlined, title: '独立评论工具',
        subtitle: '导入正文和评论 JSON，进入段评阅读器', onTap: _openReviews),
      const SizedBox(height: 12),
      _ToolCard(icon: Icons.shelves, title: '我的书库',
        subtitle: '本地书架 · 收藏 · 分类标签 · 阅读',
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => const LibraryScreen(),
        ))),
    ],
  );

  Future<List<Map<String, dynamic>>>? _history;
  bool _wasDownloading = false;

  Widget _tasks() {
    final state = ref.watch(downloadProvider);
    if (_wasDownloading && !state.isDownloading && _history != null) {
      _history = ref.read(downloadHistoryLoaderProvider)();
    }
    _wasDownloading = state.isDownloading;
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const _SectionHeading(title: '下载中心', subtitle: '实时进度与历史记录'),
        Card(child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('当前任务', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            Text(state.status),
            if (state.isDownloading) ...[
              const SizedBox(height: 12),
              LinearProgressIndicator(value: state.progress.clamp(0.0, 1.0).toDouble()),
              Text('${(state.progress.clamp(0.0, 1.0) * 100).round()}%'),
            ],
          ]),
        )),
        const SizedBox(height: 16),
        Row(children: [
          Expanded(child: Text('下载历史', style: Theme.of(context).textTheme.titleLarge)),
          IconButton(tooltip: '刷新下载历史', onPressed: () => setState(() => _history = ref.read(downloadHistoryLoaderProvider)()),
            icon: const Icon(Icons.refresh)),
        ]),
        if (kIsWeb) const Text('Web 端暂不保存跨重启下载历史。')
        else if (_page == 2 && _history != null) FutureBuilder<List<Map<String, dynamic>>>(
          future: _history,
          builder: (context, snapshot) {
            if (snapshot.hasError) return Text('无法读取历史：${snapshot.error}');
            if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
            final rows = snapshot.data!;
            if (rows.isEmpty) return const Text('暂无下载记录');
            final completed = rows.where((r) => r['status'] == '完成').length;
            final partial = rows.where((r) => r['status'] == '部分完成').length;
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('共 ${rows.length} 次 · 完成 $completed · 部分完成 $partial'),
              for (final record in rows)
                Card(child: ListTile(
                  leading: const Icon(Icons.description_outlined),
                  title: Text(record['title']?.toString() ?? '未命名'),
                  subtitle: Text([
                    record['format']?.toString() ?? '',
                    '章节 ${record['completedChapters'] ?? '?'}/${record['requestedChapters'] ?? '?'}',
                    if (record['progress'] is num) '${((record['progress'] as num).clamp(0, 1) * 100).round()}%',
                    if (record['bytes'] != null) '${record['bytes']} 字节',
                    if (record['startedAt'] != null) record['startedAt'].toString(),
                    if (record['message'] != null) record['message'].toString(),
                  ].join(' · ')),
                  trailing: Text(record['status'] == '进行中' && !state.isDownloading
                    ? '中断或未确认' : record['status']?.toString() ?? '未知'),
                )),
            ]);
          },
        ),
        if (!kIsWeb && _history == null) TextButton(onPressed: () => setState(() => _history = ref.read(downloadHistoryLoaderProvider)()),
          child: const Text('加载下载历史')),
        const SizedBox(height: 24),
        const ExpansionTile(title: Text('辅助：本地导出任务'), children: [OfflineTaskPanel()]),
      ],
    );
  }

  Future<void> _openDownloadSettings() async {
    DownloadEpubOptions initial;
    try { initial = await DownloadSettings.load(); }
    catch (_) { initial = const DownloadEpubOptions(); }
    if (!mounted) return;
    final options = await showDownloadEpubOptions(context, initial, settingsOnly: true,
      sourceAvailable: ref.read(downloadReviewSourceProvider) != null);
    if (options == null || !mounted) return;
    try {
      await DownloadSettings.save(options);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('默认 EPUB 配置已保存')));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('默认 EPUB 配置保存失败')));
    }
  }

  Widget _settings() {
    final mode = ref.watch(themeProvider);
    final palette = ref.watch(paletteProvider);
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const _SectionHeading(title: '设置', subtitle: '下载配置、排版与应用外观'),
        Card(child: ListTile(leading: const Icon(Icons.settings_outlined), title: const Text('默认 EPUB 下载配置'),
          subtitle: const Text('排版、图片、书评、段评、气泡样式'), trailing: const Icon(Icons.chevron_right), onTap: _openDownloadSettings)),
        Card(child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('显示模式', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final option in ThemeMode.values)
                ChoiceChip(
                  label: Text(switch (option) {
                    ThemeMode.system => '跟随系统',
                    ThemeMode.light => '浅色',
                    ThemeMode.dark => '深色',
                  }),
                  selected: mode == option,
                  onSelected: (_) => ref.read(themeProvider.notifier).setMode(option),
                ),
            ]),
            const SizedBox(height: 24),
            Text('主题配色', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final option in AppPalette.values)
                ChoiceChip(
                  avatar: CircleAvatar(backgroundColor: option.seed),
                  label: Text(option.label),
                  selected: palette == option,
                  onSelected: (_) => ref.read(paletteProvider.notifier).state = option,
                ),
            ]),
            const SizedBox(height: 12),
            const Text('外观设置当前仅在应用会话内保留。'),
          ]),
        )),
        const SizedBox(height: 16),
        Card(child: Column(children: [
          ListTile(
            leading: const Icon(Icons.info_outline),
            title: const Text('关于灵猫'),
            subtitle: Text(globalPackageInfo?.version ?? '开发候选'),
            onTap: () => showAboutDialog(
              context: context,
              applicationName: '灵猫小说下载器',
              applicationVersion: globalPackageInfo?.version,
              applicationIcon: Image.asset('assets/logo.png', width: 48),
              applicationLegalese: '© 2025 StarEdge Studio\nSSLA 1.0 · 仅限非商业用途',
            ),
          ),
          ListTile(
            leading: const Icon(Icons.code),
            title: const Text('项目源码'),
            onTap: () => _openLink('https://github.com/Darkspace-As/qimao-downloader-enhanced'),
          ),
          ListTile(
            leading: const Icon(Icons.description_outlined),
            title: const Text('上游项目与许可'),
            onTap: () => _openLink('https://github.com/shing-yu/swiftcat-downloader-flutter'),
          ),
        ])),
      ],
    );
  }

  Future<void> _openLink(String url) async {
    try {
      if (await launchUrl(Uri.parse(url))) return;
    } catch (_) {
      // Keep failures visible to the user.
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('无法打开链接')));
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 800;
    final pages = IndexedStack(index: _page, children: [
      _discover(), _workspace(), _tasks(), _settings(),
    ]);
    return Scaffold(
      appBar: AppBar(
        title: const Text('灵猫小说下载器'),
        actions: [
          IconButton(tooltip: '高级离线导出', onPressed: _openExport,
            icon: const Icon(Icons.menu_book_outlined)),
          IconButton(tooltip: '独立评论工具', onPressed: _openReviews,
            icon: const Icon(Icons.comment_outlined)),
        ],
      ),
      body: SafeArea(child: Row(children: [
        if (wide) ...[
          NavigationRail(
            selectedIndex: _page,
            onDestinationSelected: _select,
            labelType: NavigationRailLabelType.all,
            destinations: [
              for (var i = 0; i < _labels.length; i++)
                NavigationRailDestination(icon: Icon(_icons[i]),
                  selectedIcon: Icon(_selectedIcons[i]), label: Text(_labels[i])),
            ],
          ),
          const VerticalDivider(width: 1),
        ],
        Expanded(child: Column(children: [
          Expanded(child: pages),
          const StatusBar(),
        ])),
      ])),
      bottomNavigationBar: wide ? null : NavigationBar(
        selectedIndex: _page,
        onDestinationSelected: _select,
        destinations: [
          for (var i = 0; i < _labels.length; i++)
            NavigationDestination(icon: Icon(_icons[i]),
              selectedIcon: Icon(_selectedIcons[i]), label: _labels[i]),
        ],
      ),
    );
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({required this.title, required this.subtitle});
  final String title;
  final String subtitle;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 20),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: Theme.of(context).textTheme.headlineSmall),
      const SizedBox(height: 8),
      Text(subtitle),
    ]),
  );
}

class _ToolCard extends StatelessWidget {
  const _ToolCard({required this.icon, required this.title, required this.subtitle, required this.onTap});
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Card(child: ListTile(
    contentPadding: const EdgeInsets.all(16),
    leading: Icon(icon),
    title: Text(title),
    subtitle: Text(subtitle),
    trailing: const Icon(Icons.chevron_right),
    onTap: onTap,
  ));
}
