import 'package:flutter/material.dart';

import '../../shared/presentation/pad/app_design_tokens.dart';

/// 背单词三签 — coral AE shell + mastered green glow (dark-first).
abstract final class VocabTheme {
  static bool get _dark => AppDesignTokens.isDark;

  static Color get bg => AppDesignTokens.softWhite;
  static Color get card => AppDesignTokens.appWhite;
  static Color get accent => AppDesignTokens.navAccent;
  static Color get accentSoft => AppDesignTokens.navAccentSoft;
  static Color get onAccent => AppDesignTokens.onAccent;
  static Color get textPrimary => AppDesignTokens.textPrimary;
  static Color get textSecondary => AppDesignTokens.textSecondary;
  static Color get textMuted =>
      _dark ? const Color(0xFF6F7585) : const Color(0xFF98A2B3);
  static Color get border => AppDesignTokens.borderGray;

  /// Mastered / fully-done glow (design: neon green).
  static Color get mastered =>
      _dark ? const Color(0xFF4ADE80) : const Color(0xFF16A34A);
  static Color get masteredSoft =>
      _dark ? const Color(0xFF16322A) : const Color(0xFFDCFCE7);

  /// Legacy aliases used by older vocab widgets.
  static Color get teal => accent;
  static Color get tealMuted => accent;
  static Color get tealSoft => accentSoft;

  static List<BoxShadow> masteredGlow({double blur = 14}) => <BoxShadow>[
        BoxShadow(
          color: mastered.withValues(alpha: _dark ? 0.45 : 0.28),
          blurRadius: blur,
          spreadRadius: _dark ? 1 : 0,
        ),
      ];

  static ButtonStyle get primaryButton => FilledButton.styleFrom(
        backgroundColor: accent,
        foregroundColor: onAccent,
        minimumSize: const Size(0, 48),
        textStyle: const TextStyle(fontWeight: FontWeight.w800),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      );
}
