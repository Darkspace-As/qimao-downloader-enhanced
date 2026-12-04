// SSLA v1.0 or later; non-commercial. Updated 2026-12-01.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum AppPalette {
  mint('淡青', Color(0xFF4B8E87)),
  blue('淡蓝', Color(0xFF527DAE)),
  rose('淡粉', Color(0xFFAD7190)),
  sand('淡黄', Color(0xFF9B833E)),
  monochrome('黑白', Color(0xFF171717)),
  graphite('深灰', Color(0xFF50545B)),
  silver('淡灰', Color(0xFFB3B6BC)),
  lavender('淡紫', Color(0xFF8A78BD)),
  coral('珊瑚', Color(0xFFCE806D)),
  forest('森林', Color(0xFF557D60)),
  custom('自定义', Color(0xFF4B8E87));

  const AppPalette(this.label, this.seed);
  final String label;
  final Color seed;
}

final paletteProvider = StateProvider<AppPalette>((ref) => AppPalette.mint);
final customColorProvider = StateProvider<Color>((ref) => AppPalette.mint.seed);
final customIconProvider = StateProvider<String?>((ref) => null);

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
