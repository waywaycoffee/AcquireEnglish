import 'package:flutter/material.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';

/// Pencil 磨耳朵 CD 球：炭底 + 亮石灰强调。
abstract final class EarPolishTheme {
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
  static Color get danger => AppDesignTokens.isDark
      ? const Color(0xFFFF6B6B)
      : const Color(0xFFB42318);
  static Color get border => AppDesignTokens.isDark
      ? const Color(0xFF343845)
      : const Color(0xFFCBD5E1);
  static const Color discSilver = Color(0xFFC8CDD6);
  static const Color discCenter = Color(0xFF3A8A20);

  static ButtonStyle get primaryButton => FilledButton.styleFrom(
    backgroundColor: lime,
    foregroundColor: const Color(0xFF102000),
    minimumSize: const Size(0, 48),
    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
    textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
  );

  static ButtonStyle get ghostButton => OutlinedButton.styleFrom(
    foregroundColor: textPrimary,
    side: BorderSide(color: border),
    minimumSize: const Size(0, 48),
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
  );
}
