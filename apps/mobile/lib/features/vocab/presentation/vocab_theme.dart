import 'package:flutter/material.dart';

/// Vocab knowledge hub — dark canvas + teal accent (pairs with grammar lime).
abstract final class VocabTheme {
  static const Color bg = Color(0xFF121417);
  static const Color card = Color(0xFF1C1F26);
  static const Color teal = Color(0xFF2DD4BF);
  static const Color tealMuted = Color(0xFF14B8A6);
  static const Color tealSoft = Color(0xFF16332F);
  static const Color textPrimary = Color(0xFFF4F5F7);
  static const Color textSecondary = Color(0xFF9AA0AE);
  static const Color textMuted = Color(0xFF6F7585);
  static const Color border = Color(0xFF343845);

  static ButtonStyle get primaryButton => FilledButton.styleFrom(
        backgroundColor: teal,
        foregroundColor: const Color(0xFF042F2E),
        minimumSize: const Size(0, 48),
        textStyle: const TextStyle(fontWeight: FontWeight.w800),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      );
}
