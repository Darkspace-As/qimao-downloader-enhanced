// SSLA v1.0 or later; non-commercial. Updated 2026-12-01.
import 'package:flutter/material.dart';
import 'providers/appearance_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:window_size/window_size.dart';
import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform;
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
  final appearance=await loadAppearance();
  final palette=AppPalette.values.where((p)=>p.name==appearance['palette']).firstOrNull??AppPalette.mint;
  final mode=ThemeMode.values.where((p)=>p.name==appearance['mode']).firstOrNull??ThemeMode.system;
  final color=appearance['color'];
  final icon=appearance['icon'];
  runApp(ProviderScope(overrides:[
    paletteProvider.overrideWith((ref)=>palette),
    themeProvider.overrideWith((ref)=>ThemeNotifier()..setMode(mode)),
    customColorProvider.overrideWith((ref)=>color is int?Color(color|0xFF000000):AppPalette.mint.seed),
    customIconProvider.overrideWith((ref)=>icon is String&&icon.length<1000000?icon:null),
  ],child:const MyApp()));
}

ThemeData appTheme(AppPalette palette, Brightness brightness, {Color? customColor}) {
  final seed=palette==AppPalette.custom?customColor??palette.seed:palette.seed;
  final scheme = ColorScheme.fromSeed(seedColor: seed, brightness: brightness,
    dynamicSchemeVariant: palette==AppPalette.monochrome?DynamicSchemeVariant.monochrome:
      palette==AppPalette.graphite||palette==AppPalette.silver||palette==AppPalette.custom?DynamicSchemeVariant.fidelity:DynamicSchemeVariant.tonalSpot);
  final dark=brightness==Brightness.dark;
  final font = defaultTargetPlatform == TargetPlatform.iOS ? null : 'HarmonyOSSansSC';
  return ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    fontFamily: font,
    listTileTheme:ListTileThemeData(iconColor:scheme.primary,contentPadding:const EdgeInsets.symmetric(horizontal:18,vertical:3)),
    dividerTheme:DividerThemeData(color:scheme.outlineVariant.withValues(alpha:.55),thickness:.6),
    scaffoldBackgroundColor: Colors.transparent,
    pageTransitionsTheme: PageTransitionsTheme(builders:{
      for(final platform in TargetPlatform.values) platform: platform==TargetPlatform.iOS?const CupertinoPageTransitionsBuilder():const _GlassPageTransition(),
    }),
    navigationBarTheme: NavigationBarThemeData(backgroundColor:scheme.surface.withValues(alpha:.74),
      elevation:0,indicatorColor:scheme.primaryContainer.withValues(alpha:.86)),
    dialogTheme: DialogThemeData(backgroundColor:scheme.surfaceContainerHigh,shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(28))),
    filledButtonTheme: FilledButtonThemeData(style:FilledButton.styleFrom(minimumSize:const Size(0,48),shape:const StadiumBorder(),animationDuration:const Duration(milliseconds:320))),
    outlinedButtonTheme: OutlinedButtonThemeData(style:OutlinedButton.styleFrom(minimumSize:const Size(0,46),shape:const StadiumBorder(),animationDuration:const Duration(milliseconds:320))),
    appBarTheme: AppBarTheme(centerTitle:true,titleTextStyle:TextStyle(fontFamily:font,fontSize:18,fontWeight:FontWeight.w600,color:scheme.onSurface),
      backgroundColor: scheme.surface.withValues(alpha:.78),
      foregroundColor: scheme.onSurface,
      elevation: 0,
      scrolledUnderElevation: 0,
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: scheme.surfaceContainerLowest.withValues(alpha:dark ? .68 : .77),
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24),side:BorderSide(color:scheme.outlineVariant.withValues(alpha:.55))),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: scheme.surfaceContainerLowest.withValues(alpha:.74),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(20),
        borderSide: BorderSide(color:scheme.outlineVariant.withValues(alpha:.45)),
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
    final color=ref.watch(customColorProvider);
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
      theme: appTheme(palette, Brightness.light,customColor:color),
      darkTheme: appTheme(palette, Brightness.dark,customColor:color),
      themeAnimationDuration:const Duration(milliseconds:380),
      themeAnimationCurve:Curves.easeInOutCubic,
      builder:(context,child){
        final scheme=Theme.of(context).colorScheme;
        return DecoratedBox(decoration:BoxDecoration(gradient:LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,
          colors:[scheme.surface,Color.alphaBlend(scheme.primary.withValues(alpha:.10),scheme.surface),scheme.surfaceContainer])),
          child:child??const SizedBox.shrink());
      },
      themeMode: mode,
      home: const HomeScreen(),
    );
  }
}

class _GlassPageTransition extends PageTransitionsBuilder {
  const _GlassPageTransition();
  @override Duration get transitionDuration=>const Duration(milliseconds:420);
  @override Duration get reverseTransitionDuration=>const Duration(milliseconds:340);
  @override Widget buildTransitions<T>(PageRoute<T> route,BuildContext context,Animation<double> animation,Animation<double> secondaryAnimation,Widget child){
    final scheme=Theme.of(context).colorScheme;
    final page=DecoratedBox(decoration:BoxDecoration(gradient:LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,colors:[scheme.surface,scheme.surfaceContainer])),child:child);
    if(MediaQuery.disableAnimationsOf(context))return page;
    final curve=animation.drive(CurveTween(curve:Curves.easeInOutCubic));
    return FadeTransition(opacity:curve,child:SlideTransition(position:curve.drive(Tween(begin:const Offset(.035,.018),end:Offset.zero)),child:page));
  }
}
