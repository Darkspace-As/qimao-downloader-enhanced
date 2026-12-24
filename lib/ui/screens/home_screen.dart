// SSLA v1.0 or later; non-commercial. Updated 2026-12-01.
import 'dart:ui' show ImageFilter;
import 'package:flutter/material.dart';
import '../widgets/appearance_controls.dart';
import '../widgets/native_glass_navigation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../globals.dart';
import '../../models/book.dart';
import '../../enhanced/download/download_epub.dart';
import '../../enhanced/download/download_settings.dart';
import '../widgets/download_epub_dialog.dart';
import '../../providers/book_provider.dart';
import '../../providers/search_provider.dart';
import '../../providers/theme_provider.dart';
import '../widgets/book_detail_view.dart';
import '../widgets/search_result_view.dart';
import '../widgets/status_bar.dart';
import 'enhanced_export_screen.dart';
import 'review_tools_screen.dart';
import 'long_review_archive_screen_stub.dart' if (dart.library.io) 'long_review_archive_screen.dart';
import 'download_center_screen.dart';
import 'library_screen.dart';
import 'batch_download_screen.dart';
import 'review_diagnostics_screen.dart';
import 'fanqie_novel_screen_stub.dart' if (dart.library.io) 'fanqie_novel_screen.dart';
import '../../enhanced/download/review_checkpoint.dart';
import '../../enhanced/download/epub_source_snapshot.dart';
import '../../enhanced/download/batch_input.dart';

const _labels = ['七猫', '番茄', '书籍设置', '设置'];
const _icons = [
  Icons.explore_outlined, Icons.menu_book_outlined, Icons.auto_stories_outlined, Icons.settings_outlined,
];
const _selectedIcons = [
  Icons.explore, Icons.menu_book, Icons.auto_stories, Icons.settings,
];

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _tabMotion=AnimationController(vsync:this,duration:const Duration(milliseconds:380),value:1);
  final searchController = TextEditingController();
  final _detailKey = GlobalKey();
  int _page = 0;

  @override
  void initState() {
    super.initState();
    restoreAppIcon(ref);
  }

  @override
  void dispose() {
    _tabMotion.dispose();
    searchController.dispose();
    super.dispose();
  }

  void _select(int index) {
    FocusScope.of(context).unfocus();
    if(_page==index)return;
    setState(() => _page = index);
    if(!MediaQuery.disableAnimationsOf(context))_tabMotion.forward(from:0);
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
    final id = parseBookIdInput(input);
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
    key: const ValueKey('qimao-search-box'),
    controller: searchController,
    textInputAction: TextInputAction.search,
    onSubmitted: (_) => _performSearch(),
    decoration: InputDecoration(
      hintText: '搜索七猫小说（书名、ID 或链接）',
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      prefixIconConstraints: const BoxConstraints(minWidth: 48, minHeight: 56),
      suffixIconConstraints: const BoxConstraints(minWidth: 48, minHeight: 56),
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
        Text('七猫小说', style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 8),
        const Text('搜索小说，使用书籍设置中的默认配置下载。'),
        const SizedBox(height: 20),
        _searchField(),
        const SizedBox(height: 12),
        SizedBox(width: double.infinity, child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const BatchDownloadScreen())),
            child: InputDecorator(
              key: const ValueKey('qimao-batch-box'),
              decoration: const InputDecoration(
                contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 16),
                prefixIcon: Icon(Icons.playlist_add),
                suffixIcon: Icon(Icons.chevron_right),
                prefixIconConstraints: BoxConstraints(minWidth: 48, minHeight: 56),
                suffixIconConstraints: BoxConstraints(minWidth: 48, minHeight: 56),
              ),
              child: Text('批量导入', style: Theme.of(context).textTheme.bodyLarge),
            ),
          ),
        )),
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

  Widget _bookSettings() => ListView(padding: const EdgeInsets.all(20), children: [
    const _SectionHeading(title: '书籍设置', subtitle: '设置一次，后续下载自动使用。'),
    Card(key: const ValueKey('book-settings-group'), child: Column(children: [
            ListTile(leading: const Icon(Icons.download_outlined), title: const Text('任务管理'),
              subtitle: const Text('当前任务 · 下载历史 · 文件操作'), trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const DownloadCenterScreen()))),
            const Divider(height: 1),

      ListTile(leading: const Icon(Icons.auto_stories_outlined), title: const Text('扉页与书籍资料'),
        subtitle: const Text('单页布局、封面、署名、文案与预览'), trailing: const Icon(Icons.chevron_right),
        onTap: () => _openDownloadSettings('title')),
      const Divider(height: 1),
      ListTile(leading: const Icon(Icons.edit_note), title: const Text('本书默认资料'),
        subtitle: const Text('为当前选中的书籍保存类型、上架日期及状态'), trailing: const Icon(Icons.chevron_right),
        onTap: _openBookMetadata),
      const Divider(height: 1),
      ListTile(leading: const Icon(Icons.format_align_left), title: const Text('正文排版'),
        subtitle: const Text('排版预设、字体、行距与缩进'), trailing: const Icon(Icons.chevron_right),
        onTap: () => _openDownloadSettings('layout')),
      const Divider(height: 1),
      ListTile(leading: const Icon(Icons.collections_bookmark_outlined), title: const Text('内容收录'),
        subtitle: const Text('封面、插图、书评、段评及数量'), trailing: const Icon(Icons.chevron_right),
        onTap: () => _openDownloadSettings('content')),
      const Divider(height: 1),
      ListTile(leading: const Icon(Icons.chat_bubble_outline), title: const Text('段评气泡'),
        subtitle: const Text('数量来源、图形、颜色、大小、自定义 PNG'), trailing: const Icon(Icons.chevron_right),
        onTap: () => _openDownloadSettings('marker')),
    ])),
    const SizedBox(height: 16),
    const Text('每本书的类型、上架日期、连载状态及章节范围，可在开始下载后的任务面板调整。未知资料显示“未知”。'),
  ]);

  Future<void> _openBookMetadata() async {
    final book = ref.read(bookProvider).book;
    if (book == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('请先在七猫页选择一本小说')));
      return;
    }
    Map<String, String> saved;
    try { saved = await DownloadSettings.loadBookMetadata(book.bookId); }
    catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('书籍资料读取失败')));
      return;
    }
    if (!mounted) return;
    var category = saved['category'] ?? '';
    var date = saved['publishedDate'] ?? '';
    var status = saved['publicationStatus'] ?? '';
    final result = await Navigator.of(context).push<Map<String, String>>(MaterialPageRoute(builder: (context) {
      return Scaffold(appBar: AppBar(title: const Text('本书默认资料')),
        body: ListView(padding: const EdgeInsets.all(20), children: [
          Text(book.title, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          const Text('只影响这本书。留空恢复来源提供的资料，缺失时显示未知。'),
          const SizedBox(height: 16),
          TextFormField(initialValue: category, maxLength: 80, onChanged: (v) => category = v,
            decoration: InputDecoration(labelText: '类型', hintText: book.category ?? '自动 / 未知')),
          TextFormField(initialValue: date, maxLength: 40, onChanged: (v) => date = v,
            decoration: InputDecoration(labelText: '上架日期', hintText: book.publishedDate ?? '自动 / 未知')),
          TextFormField(initialValue: status, maxLength: 40, onChanged: (v) => status = v,
            decoration: InputDecoration(labelText: '连载状态', hintText: book.publicationStatus ?? '自动 / 未知')),
          FilledButton(onPressed: () => Navigator.pop(context, {'category': category, 'publishedDate': date, 'publicationStatus': status}),
            child: const Text('保存本书资料')),
        ]));
    }));
    if (!mounted || result == null) return;
    try {
      await DownloadSettings.saveBookMetadata(book.bookId, {...saved, ...result});
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('本书默认资料已保存')));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('保存失败')));
    }
  }

  Future<void> _openDownloadSettings(String section) async {
    DownloadEpubOptions initial;
    try { initial = await DownloadSettings.load(); }
    catch (_) { initial = const DownloadEpubOptions(); }
    Book? book = ref.read(bookProvider).book;
    if (book != null) {
      try {
        final metadata = await DownloadSettings.loadBookMetadata(book.bookId);
        book = book.copyWith(category: metadata['category'], publishedDate: metadata['publishedDate'], publicationStatus: metadata['publicationStatus']);
        initial = initial.withBookTags(book.bookId, metadata['titleTags']);
      } catch (_) {}
    }
    if (!mounted) return;
    final options = await showDownloadEpubOptions(context, initial, settingsOnly: true,
      sourceAvailable: ref.read(downloadReviewSourceProvider) != null, section: section,
      book: book);
    if (options == null || !mounted) return;
    try {
      if (section == 'title' && book != null) {
        final metadata = await DownloadSettings.loadBookMetadata(book.bookId);
        final encoded = options.bookTagsJson(book.bookId);
        if (encoded == null) { metadata.remove('titleTags'); } else { metadata['titleTags'] = encoded; }
        await DownloadSettings.saveBookMetadata(book.bookId, metadata);
      }
      await DownloadSettings.save(options.withBookTags('', null));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('默认 EPUB 配置已保存')));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('默认 EPUB 配置保存失败')));
    }
  }

  Widget _settings() => LayoutBuilder(builder: (context, constraints) => SingleChildScrollView(
    padding: const EdgeInsets.all(24),
    child: ConstrainedBox(
      constraints: BoxConstraints(minHeight: (constraints.maxHeight - 48).clamp(0.0, double.infinity).toDouble()),
      child: Column(mainAxisAlignment: MainAxisAlignment.spaceBetween, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const _SectionHeading(title: '设置', subtitle: '应用外观、下载管理与辅助工具'),
          Card(child: ListTile(leading: const Icon(Icons.palette_outlined), title: const Text('主题显示'),
            subtitle: const Text('显示模式与主题配色'), trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const _AppearanceSettingsScreen())))),
          const SizedBox(height: 12),
          Card(child: Column(children: [
            ListTile(leading: const Icon(Icons.menu_book_outlined), title: const Text('高级离线导出'),
              subtitle: const Text('TXT / EPUB3 · 排版 · 封面'), trailing: const Icon(Icons.chevron_right), onTap: _openExport),
            const Divider(height: 1),
            ListTile(leading: const Icon(Icons.comment_outlined), title: const Text('独立评论工具'),
              subtitle: const Text('导入正文与评论 JSON'), trailing: const Icon(Icons.chevron_right), onTap: _openReviews),
            const Divider(height: 1),
            ListTile(leading: const Icon(Icons.storage_outlined), title: const Text('评论临时处理区'),
              subtitle: const Text('JSONL / SQLite · 分卷 EPUB'), trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const LongReviewArchiveScreen()))),
            const Divider(height: 1),
            ListTile(leading: const Icon(Icons.shelves), title: const Text('我的书库'),
              subtitle: const Text('本地书架 · 收藏 · 分类标签'), trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const LibraryScreen()))),
          ])),
        ]),
        Padding(padding: const EdgeInsets.only(top: 32), child: Card(child: Column(children: [
          ListTile(leading: const Icon(Icons.help_outline), title: const Text('使用指南'),
            subtitle: const Text('操作说明 · 工具与诊断 · 关于猫番'),
            trailing: const Icon(Icons.chevron_right), onTap: _openGuide),
        ]))),
      ]),
    ),
  ));

  void _openGuide() => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => Scaffold(
    appBar: AppBar(title: const Text('使用指南')),
    body: ListView(padding: const EdgeInsets.all(20), children: [
      Card(child: Column(children:[
        ListTile(leading:const Icon(Icons.build_outlined),title:const Text('工具与诊断'),subtitle:const Text('评论授权、诊断日志与缓存维护'),trailing:const Icon(Icons.chevron_right),
          onTap:()=>Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>const _MaintenanceSettingsScreen()))),
        const Divider(height:1),
        ListTile(leading:const Icon(Icons.info_outline),title:const Text('关于猫番'),trailing:const Icon(Icons.chevron_right),onTap:_openAbout),
      ])),
      const SizedBox(height:24),
      const Text('1. 书籍设置', style: TextStyle(fontWeight: FontWeight.bold)),
      const Text('先设置扉页、排版、评论和气泡，保存后下载时自动使用。'),
      const SizedBox(height: 20),
      const Text('2. 搜索与下载', style: TextStyle(fontWeight: FontWeight.bold)),
      const Text('七猫页搜索小说或输入书籍 ID，点开始下载。默认整本；展开本次任务可改章节范围与资料。'),
      const SizedBox(height: 20),
      const Text('3. 管理文件', style: TextStyle(fontWeight: FontWeight.bold)),
      const Text('书籍设置 → 任务管理，查看文件是否存在、打开、另存副本或分别删除历史和文件。'),
      const SizedBox(height: 20),
      const Text('4. 评论与兼容性', style: TextStyle(fontWeight: FontWeight.bold)),
      const Text('在设置中确认有权访问评论后，可自动读取评价并在下载时收录；评论不完整仍保留正文。扉页固定版式需阅读器支持，正文仍可调整字号。'),
    ]),
  )));

  void _openAbout() => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => Scaffold(
    appBar: AppBar(title: const Text('关于猫番')),
    body: ListView(padding: const EdgeInsets.all(20), children: [
      const Center(child:AppBrandIcon(size:72)),
      const SizedBox(height: 12),
      const Center(child: Text('猫番 MaoFan · EPUB First')),
      Center(child: Text(globalPackageInfo==null?'开发候选':'${globalPackageInfo!.version} · 构建 ${globalPackageInfo!.buildNumber}')),
      const SizedBox(height: 20),
      ListTile(title: const Text('项目源码'), trailing: const Icon(Icons.open_in_new),
        onTap: () => _openLink('https://github.com/Darkspace-As/qimao-downloader-enhanced')),
      ListTile(title: const Text('上游项目与许可'), trailing: const Icon(Icons.open_in_new),
        onTap: () => _openLink('https://github.com/shing-yu/swiftcat-downloader-flutter')),
      const Text('© 2025 StarEdge Studio · SSLA 1.0 · 非商业用途'),
    ]),
  )));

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
    final size = MediaQuery.sizeOf(context);
    final safeWidth = size.width - MediaQuery.paddingOf(context).horizontal;
    final wide = safeWidth >= 800 || (safeWidth >= 680 && size.height < 480);
    final pages = IndexedStack(index: _page, children: [
      _discover(), const FanqieNovelScreen(), _bookSettings(), _settings(),
    ]);
    return Scaffold(
      appBar: AppBar(
        title: const Text('猫番'),
        flexibleSpace:ClipRect(child:BackdropFilter(filter:ImageFilter.blur(sigmaX:18,sigmaY:18),child:const SizedBox.expand())),
        leading:const Padding(padding:EdgeInsets.all(12),child:AppBrandIcon()),

      ),
      body: SafeArea(child: Row(children: [
        if (wide) ...[
          NavigationRail(
            scrollable: true,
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
          Expanded(child: FadeTransition(opacity:_tabMotion.drive(CurveTween(curve:Curves.easeOutCubic)).drive(Tween<double>(begin:.78,end:1)),child:pages)),
          const StatusBar(),
        ])),
      ])),
      bottomNavigationBar: wide ? null : NativeGlassNavigation(
        selectedIndex: _page, onSelected: _select,
        fallback: SafeArea(top:false, bottom:false, child: Padding(padding:const EdgeInsets.fromLTRB(12,0,12,8),child:ClipRRect(borderRadius:BorderRadius.circular(32),child:BackdropFilter(filter:ImageFilter.blur(sigmaX:18,sigmaY:18),child:NavigationBar(
        animationDuration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds:380),
        labelBehavior: MediaQuery.textScalerOf(context).scale(12) > 18
            ? NavigationDestinationLabelBehavior.onlyShowSelected : NavigationDestinationLabelBehavior.alwaysShow,
        selectedIndex: _page,
        onDestinationSelected: _select,
        destinations: [
          for (var i = 0; i < _labels.length; i++)
            NavigationDestination(icon: Icon(_icons[i]),
              selectedIcon: Icon(_selectedIcons[i]), label: _labels[i]),
        ],
      )))))),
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

class _AppearanceSettingsScreen extends ConsumerWidget {
  const _AppearanceSettingsScreen();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(themeProvider);
    final palette = ref.watch(paletteProvider);
    return Scaffold(appBar: AppBar(title: const Text('主题显示')),
      body: ListView(padding: const EdgeInsets.all(20), children: [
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
                  onSelected: (_) {ref.read(themeProvider.notifier).setMode(option);saveAppearanceWithFeedback(context,ref);},
                ),
            ]),
            const SizedBox(height: 24),
            Text('主题配色', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final option in AppPalette.values)
                ChoiceChip(
                  avatar: CircleAvatar(backgroundColor: option==AppPalette.custom?ref.watch(customColorProvider):option.seed),
                  label: Text(option.label),
                  selected: palette == option,
                  onSelected: (_) {ref.read(paletteProvider.notifier).state = option;saveAppearanceWithFeedback(context,ref);},
                ),
            ]),
            const SizedBox(height: 12),
            const AppearanceControls(),
          ]),
        )),
        const SizedBox(height: 16),
      ]));
  }
}

class _MaintenanceSettingsScreen extends ConsumerStatefulWidget {
  const _MaintenanceSettingsScreen();
  @override
  ConsumerState<_MaintenanceSettingsScreen> createState() => _MaintenanceSettingsScreenState();
}
class _MaintenanceSettingsScreenState extends ConsumerState<_MaintenanceSettingsScreen> {
  bool _savingReviewConsent = false;
  @override
  Widget build(BuildContext context) {
    final consent = ref.watch(reviewConsentProvider);
    return Scaffold(appBar: AppBar(title: const Text('工具与诊断')),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        Card(child: Column(children: [
          ListTile(leading: const Icon(Icons.bug_report_outlined), title: const Text('诊断日志'),
            subtitle: const Text('查看、复制和导出 TXT 日志'), trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ReviewDiagnosticsScreen()))),
          const Divider(height: 1),
          ListTile(leading: const Icon(Icons.storage_outlined), title: const Text('清除评论采集缓存'),
            subtitle: const Text('已完成任务自动清理；未完成评论断点最长保留 24 小时'),
            onTap: ref.watch(downloadProvider).isDownloading ? null : () async {
              final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
                title: const Text('清除评论缓存？'), content: const Text('已保存的评论采集进度将被清除。'),
                actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
                  FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('清除'))]));
              if (!mounted || confirmed != true || ref.read(downloadProvider).isDownloading) return;
              try {
                await ReviewCheckpoint.clearAll();
                if (!mounted) return;
                ref.read(qimaoCollectorProvider).clearCache();
                if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('评论采集缓存已清除')));
              } catch (_) {
                if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('缓存清除失败')));
              }
            }),
          const Divider(height: 1),
          ListTile(leading: const Icon(Icons.archive_outlined), title: const Text('清除 EPUB 补评快照'),
            subtitle: const Text('清除原文章节缓存，不删除已经导出的 EPUB'),
            onTap: ref.watch(downloadProvider).isDownloading ? null : () async {
              final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
                title: const Text('清除补评快照？'), content: const Text('清除后对应文件无法直接自动补评。'),
                actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
                  FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('清除'))]));
              if (!mounted || confirmed != true || ref.read(downloadProvider).isDownloading) return;
              try {
                await EpubSourceSnapshot.clearAll();
                if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('补评快照已清除')));
              } catch (_) {
                if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('快照清除失败')));
              }
            }),
        ])),
        const SizedBox(height: 16),
        Card(child: Column(children: [
          SwitchListTile(title: const Text('授权访问并自动加载评论'),
            subtitle: const Text('仅在拥有合法访问与使用权时开启。开启后选中书籍自动读取评分与首批书评，下载时按收录设置匹配段评；可随时关闭。'),
            value: consent.asData?.value ?? false,
            onChanged: consent.isLoading || _savingReviewConsent ? null : (value) async {
              setState(() => _savingReviewConsent = true);
              try {
                await DownloadSettings.saveReviewConsent(value);
                if (!mounted) return;
                ref.invalidate(reviewConsentProvider);
                if (!value) {
                  ref.read(qimaoCollectorProvider).clearCache();
                } else {
                  final book = ref.read(bookProvider).book;
                  if (book != null) await ref.read(autoBookReviewLoaderProvider)(book);
                }
              } catch (_) {
                if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('授权设置保存失败')));
              } finally {
                if (mounted) setState(() => _savingReviewConsent = false);
              }
            }),
          if (consent.hasError) const ListTile(title: Text('无法读取授权设置，自动访问已禁用')),
        ])),
        const SizedBox(height: 16),
      ]));
  }
}
