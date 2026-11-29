import 'package:flutter/material.dart';

/// Pencil 磨耳朵 CD 球：炭底 + 亮石灰强调。
abstract final class EarPolishTheme {
  static const Color bg = Color(0xFF121417);
  static const Color card = Color(0xFF1C1F26);
  static const Color cardElevated = Color(0xFF252A33);
  static const Color lime = Color(0xFF8CFF00);
  static const Color limeMuted = Color(0xFF6EC207);
  static const Color limeSoft = Color(0xFF1E3A22);
  static const Color textPrimary = Color(0xFFF4F5F7);
  static const Color textSecondary = Color(0xFF9AA0AE);
  static const Color textMuted = Color(0xFF6F7585);
  static const Color danger = Color(0xFFFF6B6B);
  static const Color border = Color(0xFF343845);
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
        side: const BorderSide(color: border),
        minimumSize: const Size(0, 48),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      );
}
