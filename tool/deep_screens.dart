// Separate simulator-only entry point. No fixture, navigation driver or
// consent override is used by lib/main.dart or the device Release build.
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:swiftcat_downloader/main.dart' show appTheme;
import 'package:swiftcat_downloader/models/book.dart';
import 'package:swiftcat_downloader/providers/theme_provider.dart';
import 'package:swiftcat_downloader/providers/book_provider.dart';
import 'package:swiftcat_downloader/providers/reader_tasks.dart';
import 'package:swiftcat_downloader/ui/screens/home_screen.dart';
import 'package:swiftcat_downloader/ui/screens/account_screen.dart';
import 'package:swiftcat_downloader/ui/screens/library_screen.dart';
import 'package:swiftcat_downloader/ui/screens/enhanced_export_screen.dart';
import 'package:swiftcat_downloader/ui/screens/download_center_screen.dart';
import 'package:swiftcat_downloader/ui/screens/book_review_preview_screen.dart';
import 'package:swiftcat_downloader/ui/widgets/reader_book_detail.dart';
import 'package:swiftcat_downloader/ui/widgets/download_epub_dialog.dart';
import 'package:swiftcat_downloader/enhanced/download/download_epub.dart';
import 'package:swiftcat_downloader/enhanced/reviews/review.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final directory = await getApplicationDocumentsDirectory();
  File signal(String name) => File('${directory.path}/$name');
  final batch = Platform.environment['MAOFAN_SUITE'];
  final screens = switch (batch) {
    'design' => {'title', 'title-layout', 'marker', 'layout', 'content'},
    'tools' => {'tasks', 'accounts', 'theme', 'library', 'export'},
    'browse' => {'qimao', 'fanqie', 'book-settings', 'settings', 'reviews'},
    'details' => {'qimao-detail', 'catalog', 'fanqie-detail'},
    _ => throw StateError('Unknown screenshot suite'),
  };
  FlutterError.onError = (e) {
    FlutterError.presentError(e);
    signal(
      'failed',
    ).writeAsStringSync(e.exceptionAsString(), mode: FileMode.append);
  };
  if (await const MethodChannel(
        'maofan/glass',
      ).invokeMethod<bool>('supported') !=
      true) {
    signal('failed').writeAsStringSync('Missing native bridge');
    return;
  }
  final navigator = GlobalKey<NavigatorState>();
  final book = Book(
    bookId: '123',
    title: '山月与松风',
    author: '离线样书',
    intro: '沿着溪流向山上走去，天色渐暗，林梢升起一轮明月。',
    wordsNum: 197200,
    tags: '山川、旅行、随笔',
    category: '散文',
    scoreText: '9.4',
    evaluationCount: '126',
    publicationStatus: '已完结',
    imgUrl: '',
    catalog: [
      for (var i = 1; i <= 121; i++)
        BookChapter(id: '$i', sort: i, title: '第$i章 溪畔'),
    ],
  );
  final rows = [
    Review(type: ReviewType.book, id: 'a', body: '读到山间夜色的那一段，仿佛也听见溪水流过。'),
    Review(type: ReviewType.book, id: 'b', rating: 2),
  ];
  runApp(
    ProviderScope(
      overrides: [reviewConsentProvider.overrideWith((ref) async => false)],
      child: MaterialApp(
        navigatorKey: navigator,
        debugShowCheckedModeBanner: false,
        theme: appTheme(AppPalette.mint, Brightness.light),
        darkTheme: appTheme(AppPalette.mint, Brightness.dark),
        builder: (context, child) => ColoredBox(
          color: Theme.of(context).colorScheme.surface,
          child: child!,
        ),
        home: const HomeScreen(),
      ),
    ),
  );
  await WidgetsBinding.instance.endOfFrame;
  Future<void> capture(String name) async {
    await Future<void>.delayed(const Duration(milliseconds: 1250));
    await WidgetsBinding.instance.endOfFrame;
    signal('next').writeAsStringSync(name);
    signal('next').renameSync(signal('ready').path);
    for (var i = 0; i < 480 && signal('ready').existsSync(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    if (signal('ready').existsSync()) {
      throw StateError('Simulator capture timeout');
    }
  }

  if (screens.contains('qimao')) await capture('qimao');
  final nav = navigator.currentState!;
  Future<void> openTile(String name) async {
    Element? match;
    void visit(Element e) {
      final w = e.widget;
      if (w is ListTile && w.title is Text && (w.title as Text).data == name) {
        match = e;
      }
      e.visitChildren(visit);
    }

    for (int i = 0; i < 8 && match == null; i++) {
      ScrollableState? scroll;
      void walk(Element e) {
        if (e is StatefulElement &&
            e.state is ScrollableState &&
            ModalRoute.of(e)?.isCurrent == true) {
          final state = e.state as ScrollableState;
          if (state.axisDirection == AxisDirection.down) scroll ??= state;
        }
        e.visitChildren(walk);
      }

      visit(nav.context as Element);
      if (match != null) break;
      walk(nav.context as Element);
      final pos = scroll?.position;
      if (pos != null) {
        pos.jumpTo((pos.pixels + 300).clamp(0.0, pos.maxScrollExtent));
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    if (match == null) {
      signal('failed').writeAsStringSync('Missing tile $name');
      throw StateError('Missing tile');
    }
    await Scrollable.ensureVisible(match!);
    (match!.widget as ListTile).onTap!();
  }

  Future<void> back() async {
    nav.pop();
    await Future<void>.delayed(const Duration(milliseconds: 750));
  }

  for (final entry in <String, Widget>{
    'fanqie': const HomeScreen(initialTab: 1),
    'book-settings': const HomeScreen(initialTab: 2),
    'settings': const HomeScreen(initialTab: 3),
    'qimao-detail': ReaderBookDetail(book: book, site: ReaderSite.qimao),
    'fanqie-detail': ReaderBookDetail(book: book, site: ReaderSite.fanqie),
    'reviews': BookReviewPreviewScreen(
      title: book.title,
      source: '七猫',
      rows: rows,
      status: '离线样书',
      reportedTotal: 2,
    ),
    'tasks': const DownloadCenterScreen(),
    'accounts': const AccountScreen(),
    'theme': const AppearanceSettingsScreen(),
    'library': const LibraryScreen(),
    'export': const EnhancedExportScreen(),
  }.entries) {
    if (!screens.contains(entry.key)) continue;
    nav.push(MaterialPageRoute<void>(builder: (_) => entry.value));
    await capture(entry.key);
    if (entry.key == 'qimao-detail') {
      await openTile('完整目录');
      await capture('catalog');
      await back();
    }
    await back();
  }
  if (batch == 'design') {
    for (final section in ['title', 'marker', 'layout', 'content']) {
      final overlay = nav.overlay;
      if (overlay == null || !overlay.mounted) return;
      showDownloadEpubOptions(
        overlay.context,
        const DownloadEpubOptions(),
        sourceAvailable: false,
        settingsOnly: true,
        section: section,
      );
      await capture(section);
      if (section == 'title') {
        await openTile('扉页文字与布局');
        await capture('title-layout');
        await back();
      }
      await back();
    }
  }
  signal('done').writeAsStringSync('ok');
}
