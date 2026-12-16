import 'package:flutter/material.dart';

import '../../shared/presentation/pad/app_design_tokens.dart';

/// 词书 / 句型书架 palette — coral AE shell (same as home), dark-first.
class WordBookLibraryTheme {
  const WordBookLibraryTheme({
    required this.canvas,
    required this.title,
    required this.subtitle,
    required this.wood,
    required this.woodInner,
    required this.card,
    required this.accent,
    required this.onAccent,
    required this.chip,
    required this.success,
  });

  final Color canvas;
  final Color title;
  final Color subtitle;
  final Color wood;
  final Color woodInner;
  final Color card;
  final Color accent;
  final Color onAccent;
  final Color chip;

  /// Downloaded / on-shelf badge (teal, readable on cover art).
  final Color success;

  /// Coral AE dark (matches home / learn player).
  static const WordBookLibraryTheme dark = WordBookLibraryTheme(
    canvas: Color(0xFF101C26),
    title: Color(0xFFF3F4F6),
    subtitle: Color(0xFFACBECA),
    wood: Color(0xFF263947),
    woodInner: Color(0xFF1C2B38),
    card: Color(0xFF1C2B38),
    accent: Color(0xFF66E2C8),
    onAccent: Color(0xFF103435),
    chip: Color(0xFF163F40),
    success: Color(0xFF40C4AA),
  );

  /// Light twin (teal accent — same as app light shell).
  static const WordBookLibraryTheme light = WordBookLibraryTheme(
    canvas: Color(0xFFF4F7F7),
    title: Color(0xFF162E36),
    subtitle: Color(0xFF586F7B),
    wood: Color(0xFFE8EAED),
    woodInner: Color(0xFFFFFFFF),
    card: Color(0xFFFFFFFF),
    accent: Color(0xFF006D60),
    onAccent: Color(0xFFFFFFFF),
    chip: Color(0xFFD6F4EC),
    success: Color(0xFF0F766E),
  );

  static WordBookLibraryTheme of(BuildContext context) {
    final Brightness brightness = Theme.of(context).brightness;
    AppDesignTokens.brightness = brightness;
    return brightness == Brightness.dark ? dark : light;
  }

  static const List<Color> coverPalette = <Color>[
    Color(0xFF66E2C8),
    Color(0xFF40C4AA),
    Color(0xFF4B8EFF),
    Color(0xFFCFA03C),
    Color(0xFF5E2430),
    Color(0xFF163F40),
    Color(0xFF1F4F55),
    Color(0xFF55602E),
  ];

  static Color coverColor(String seed, [int? index]) {
    final int hash = seed.runes.fold<int>(0, (int a, int b) => a + b);
    return coverPalette[(index ?? hash) % coverPalette.length];
  }
}
