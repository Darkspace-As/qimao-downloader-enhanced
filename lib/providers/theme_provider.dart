// SSLA v1.0 or later; non-commercial. Updated 2026-12-01.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum AppPalette {
  mint('淡青', Color(0xFF4B8E87)),
  blue('淡蓝', Color(0xFF527DAE)),
  rose('淡粉', Color(0xFFAD7190)),
  sand('淡黄', Color(0xFF9B833E));

  const AppPalette(this.label, this.seed);
  final String label;
  final Color seed;
}

final paletteProvider = StateProvider<AppPalette>((ref) => AppPalette.mint);

class ThemeNotifier extends StateNotifier<ThemeMode> {
  ThemeNotifier() : super(ThemeMode.system);

  void setMode(ThemeMode mode) => state = mode;

  void toggleTheme(Brightness currentBrightness) {
    state = currentBrightness == Brightness.dark
        ? ThemeMode.light
        : ThemeMode.dark;
  }
}

final themeProvider = StateNotifierProvider<ThemeNotifier, ThemeMode>((ref) {
  return ThemeNotifier();
});
