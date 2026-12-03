// SSLA v1.0 or later; non-commercial. Updated 2026-12-01.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:window_size/window_size.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'dart:io' show Platform;
import 'package:path_provider/path_provider.dart';
import 'enhanced/download/review_diagnostics.dart';
import 'enhanced/download/review_checkpoint.dart';
import 'enhanced/download/epub_source_snapshot.dart';
import 'enhanced/download/continuous_review_workspace.dart';

import 'ui/screens/home_screen.dart';
import 'providers/theme_provider.dart';
import 'globals.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initGlobalPackageInfo();
  if (!kIsWeb) {
    try {
      final path = (await getApplicationSupportDirectory()).path;
      ReviewDiagnostics.configureDirectory(path);
      ReviewCheckpoint.configureDirectory(path);
      EpubSourceSnapshot.configureDirectory(path);
      ContinuousReviewWorkspace.configureDirectory(path);
      await EpubSourceSnapshot.purgeAbandonedStaging();
      await ContinuousReviewWorkspace.purgeExpired();
    }
    catch (_) { /* Fall back to in-memory diagnostics if storage is unavailable. */ }
  }
  if (!kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
    setWindowTitle('猫番');
  }
  runApp(const ProviderScope(child: MyApp()));
}

ThemeData appTheme(AppPalette palette, Brightness brightness) {
  final scheme = ColorScheme.fromSeed(seedColor: palette.seed, brightness: brightness);
  return ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    fontFamily: 'HarmonyOSSansSC',
    scaffoldBackgroundColor: scheme.surface,
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      foregroundColor: scheme.onSurface,
      elevation: 0,
      scrolledUnderElevation: 0,
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: scheme.surfaceContainerLow,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: scheme.surfaceContainerLow,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(20),
        borderSide: BorderSide.none,
      ),
    ),
  );
}

class MyApp extends ConsumerWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(themeProvider);
    final palette = ref.watch(paletteProvider);
    return MaterialApp(
      title: '猫番',
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ],
      debugShowCheckedModeBanner: false,
      theme: appTheme(palette, Brightness.light),
      darkTheme: appTheme(palette, Brightness.dark),
      themeMode: mode,
      home: const HomeScreen(),
    );
  }
}
