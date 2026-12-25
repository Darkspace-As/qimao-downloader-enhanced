// Separate simulator-only entry point. No fixture, navigation driver or
// consent override is used by lib/main.dart or the device Release build.
import 'dart:io';
import 'dart:convert';
import 'package:sqflite/sqflite.dart' show databaseFactory;
import 'package:swiftcat_downloader/enhanced/library/library_store.dart';
import 'package:swiftcat_downloader/ui/screens/epub_configuration_editor.dart';
import 'package:swiftcat_downloader/enhanced/epub_configuration.dart';
import 'package:swiftcat_downloader/ui/widgets/appearance_controls.dart';
import 'package:swiftcat_downloader/ui/widgets/review_task_budget_dialog.dart';
import 'package:crypto/crypto.dart';
import 'package:swiftcat_downloader/enhanced/download/publication_digest.dart';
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
import 'package:swiftcat_downloader/ui/screens/library_screen_native.dart';
import 'package:swiftcat_downloader/ui/screens/enhanced_export_screen.dart';
import 'package:swiftcat_downloader/ui/screens/download_center_screen.dart';
import 'package:swiftcat_downloader/ui/screens/book_review_preview_screen.dart';
import 'package:swiftcat_downloader/ui/widgets/book_prompts.dart';
import 'package:swiftcat_downloader/ui/widgets/book_actions.dart';
import 'package:swiftcat_downloader/ui/widgets/book_report.dart';
import 'package:swiftcat_downloader/enhanced/download/paragraph_coverage.dart';
import 'package:swiftcat_downloader/ui/widgets/reader_book_detail.dart';
import 'package:swiftcat_downloader/ui/widgets/download_epub_dialog.dart';
import 'package:swiftcat_downloader/enhanced/download/download_epub.dart';
import 'package:swiftcat_downloader/enhanced/reviews/review.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final directory = await getApplicationDocumentsDirectory();
  File signal(String name) => File('${directory.path}/$name');
  FlutterError.onError = (e) {
    FlutterError.presentError(e);
    signal(
      'failed',
    ).writeAsStringSync(e.exceptionAsString(), mode: FileMode.append);
  };
  try {
    await drive(signal);
  } catch (error) {
    // Report the stage and type without dumping payloads into Actions.
    signal('failed').writeAsStringSync(
      'Driver stopped (${error.runtimeType})',
      mode: FileMode.append,
    );
    rethrow;
  }
}

Future<void> drive(File Function(String) signal) async {
  void stage(String name) => signal('stage').writeAsStringSync(name);
  const glass = MethodChannel('maofan/glass');
  stage('system digest');
  final bytes = Uint8List.fromList(List.generate(131079, (i) => i & 255));
  if (!usesSystemDigest ||
      photoDigest(bytes) != sha256.convert(bytes).toString()) {
    throw StateError('Simulator file verification provider unavailable');
  }
  stage('native support');
  if (await glass.invokeMethod<bool>('supported') != true) {
    throw StateError('Missing native bridge');
  }
  stage('simulator idle timer');
  if (await glass.invokeMethod<bool>('keepSimulatorAwake') != true) {
    throw StateError('Simulator did not disable idle timer');
  }
  stage('runApp');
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
    Review(
      type: ReviewType.book,
      id: 'a',
      nickname: '山间来信',
      likes: 12,
      body: '读到山间夜色的那一段，仿佛也听见溪水流过。\n翻回第一章，才明白那盏灯为什么一直没有熄灭。',
    ),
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
  stage('first frame');
  await WidgetsBinding.instance.endOfFrame;
  const prompts = MethodChannel('maofan/prompts');
  if (await prompts.invokeMethod<bool>('traceNativePrompts') != true) {
    throw StateError('Missing native presentation observer');
  }
  Future<void> capture(String name, {String? nativeKind}) async {
    stage('render $name');
    await Future<void>.delayed(const Duration(milliseconds: 1250));
    if (nativeKind == null) {
      await WidgetsBinding.instance.endOfFrame.timeout(
        const Duration(seconds: 10),
      );
    } else {
      // A Flutter frame cannot attest to the native sheet above it. Require
      // UIKit's own presentation completion and a window-attached view.
      stage('native presentation $name');
      var visible = false;
      final wait = Stopwatch()..start();
      while (wait.elapsed < const Duration(seconds: 150)) {
        final kind = await prompts
            .invokeMethod<String>('visibleNativePrompt')
            .timeout(const Duration(seconds: 150));
        if (kind == nativeKind) {
          visible = true;
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
      if (!visible) throw StateError('Native prompt not visible');
      stage('stable native sheet $name');
    }
    signal('next').writeAsStringSync(name);
    signal('next').renameSync(signal('ready').path);
    for (var i = 0; i < 480 && signal('ready').existsSync(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    if (signal('ready').existsSync()) {
      signal('failed').writeAsStringSync('Capture timeout on $name');
      throw StateError('Simulator capture timeout');
    }
  }

  await capture('qimao');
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

  // Exercise the device SQLite plugin on a private disposable database.
  // A screenshot of an SQL error can be nonblank and unique.
  Future<LibraryStore> openFixture() async {
    final dir = await Directory.systemTemp.createTemp('maofan-library-');
    final path = '${dir.path}/fixture.sqlite';
    final source = jsonEncode({
      'bookId': 'fixture-book',
      'title': book.title,
      'author': book.author,
      'chapters': [
        {'id': 'c1', 'title': '溪谷', 'content': book.intro},
      ],
    });
    final writer = await LibraryStore.open(databaseFactory, path);
    try {
      await writer.importSource(source);
      await writer.setFavorite('fixture-book', true);
    } finally {
      await writer.close();
    }
    final reader = await LibraryStore.open(databaseFactory, path);
    try {
      if (await reader.readSource('fixture-book') != source ||
          !(await reader.list()).single.favorite) {
        throw StateError('Library round trip failed');
      }
      stage('library reopened');
      return reader;
    } catch (_) {
      await reader.close();
      rethrow;
    }
  }

  Future<void> verifyShelf() async {
    stage('library database');
    for (var i = 0; i < 120; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      var loaded = false, failed = false;
      void inspect(Element e) {
        final w = e.widget;
        if (w is Text && ModalRoute.of(e)?.isCurrent == true) {
          if (w.data == '共 1 本 · 当前 1 本') loaded = true;
          if (w.data == '重新加载书库') failed = true;
        }
        e.visitChildren(inspect);
      }

      inspect(nav.context as Element);
      if (failed) throw StateError('Could not open the library');
      if (loaded) return;
    }
    throw StateError('Library list did not load');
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
    'library': LibraryScreen(openStore: openFixture),
    'export': const EnhancedExportScreen(),
  }.entries) {
    nav.push(MaterialPageRoute<void>(builder: (_) => entry.value));
    if (entry.key == 'library') await verifyShelf();
    await capture(entry.key);
    final primary = switch (entry.key) {
      'reviews' => 'review-report',
      'book-settings' => 'metadata-form',
      'settings' => 'cleanup-confirm',
      'tasks' => 'budget-form',
      'theme' => 'color-form',
      'library' => 'library-form',
      'export' => 'typography-form',
      _ => null,
    };
    for (final sheet in [
      ?primary,
      if (entry.key == 'tasks') 'coverage-report',
    ]) {
      final context = nav.overlay!.context;
      if (!context.mounted) throw StateError('Missing overlay');
      final Future<Object?> prompt = switch (sheet) {
        'review-report' => showReviewDetail(context, rows.first),
        'coverage-report' => showCoverageReport(
          context,
          ParagraphCoverage.parse('CCCNPPUU')!,
          const {
            'writtenParagraph': 15,
            'writtenParagraphChapters': 5,
            'matchedTargetRows': 18,
            'matchedSourceRows': 42,
            'historicalParagraphCoverageV1': 'CCCNPPNC',
          },
        ),
        'metadata-form' => editBookMetadata(context, book, const {}),
        'budget-form' => chooseReviewTaskBudget(
          context,
          initial: 100,
          title: '收录额度',
        ),
        'library-form' => chooseLibraryFileAction(context),
        'color-form' => pickBookColor(context, const Color(0xff23817c)),
        'typography-form' => editBookTypography(
          context,
          const EpubConfiguration(),
          unsupported: () => throw StateError('Missing typography bridge'),
        ),
        _ => confirmClearReviewCache(context),
      };
      final edit = sheet != 'cleanup-confirm';
      await capture(
        sheet,
        nativeKind: sheet.endsWith('-report')
            ? 'report'
            : sheet == 'library-form'
            ? 'actions'
            : edit
            ? 'editor'
            : 'confirmation',
      );
      stage('dismiss native prompt');
      if (await prompts.invokeMethod<bool>('dismissPrompt') != true ||
          await prompt.timeout(const Duration(seconds: 5)) !=
              (edit ? null : false)) {
        throw StateError('Native prompt did not cancel');
      }
    }
    if (entry.key == 'qimao-detail') {
      await openTile('完整目录');
      await capture('catalog');
      await back();
    }
    await back();
  }
  if (nav.mounted) {
    for (final section in ['content', 'title', 'marker', 'layout']) {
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
