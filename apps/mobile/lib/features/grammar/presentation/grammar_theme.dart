import 'package:flutter/material.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';

/// Grammar hub: charcoal + lime (matches design exports).
abstract final class GrammarTheme {
  static Color get bg => AppDesignTokens.isDark
      ? const Color(0xFF121417)
      : const Color(0xFFF5F7F9);
  static Color get card => AppDesignTokens.isDark
      ? const Color(0xFF1C1F26)
      : const Color(0xFFFFFFFF);
  static Color get cardElevated => AppDesignTokens.isDark
      ? const Color(0xFF252A33)
      : const Color(0xFFE8EEF5);
  static const Color lime = Color(0xFF8CFF00);
  static Color get limeMuted => AppDesignTokens.isDark
      ? const Color(0xFF6EC207)
      : const Color(0xFF236335);
  static Color get limeSoft => AppDesignTokens.isDark
      ? const Color(0xFF1E3A22)
      : const Color(0xFFDDF3E3);
  static Color get textPrimary => AppDesignTokens.isDark
      ? const Color(0xFFF4F5F7)
      : const Color(0xFF141E29);
  static Color get textSecondary => AppDesignTokens.isDark
      ? const Color(0xFF9AA0AE)
      : const Color(0xFF44566A);
  static Color get textMuted => AppDesignTokens.isDark
      ? const Color(0xFF6F7585)
      : const Color(0xFF536276);
  static Color get border => AppDesignTokens.isDark
      ? const Color(0xFF343845)
      : const Color(0xFFCBD5E1);

  static ButtonStyle get primaryButton => FilledButton.styleFrom(
    backgroundColor: lime,
    foregroundColor: const Color(0xFF102000),
    minimumSize: const Size(0, 48),
    textStyle: const TextStyle(fontWeight: FontWeight.w800),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
  );
}
