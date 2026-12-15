import 'package:flutter/material.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';

/// 「复习」方向：深炭底 + 珊瑚红强调（与首页设计稿一致）。
abstract final class ReviewRecallTheme {
  static Color get bg => AppDesignTokens.isDark
      ? const Color(0xFF1A1B1E)
      : const Color(0xFFF5F7F9);
  static Color get card => AppDesignTokens.isDark
      ? const Color(0xFF25262B)
      : const Color(0xFFFFFFFF);
  static Color get cardOlive => AppDesignTokens.isDark
      ? const Color(0xFF2A3324)
      : const Color(0xFFE1F2E1);
  static Color get cardDanger => AppDesignTokens.isDark
      ? const Color(0xFF2C2222)
      : const Color(0xFFFCE7E7);
  static const Color lime = Color(0xFFF26D5B);
  static Color get limeMuted => AppDesignTokens.isDark
      ? const Color(0xFFC45A4B)
      : const Color(0xFF236335);
  static Color get textPrimary => AppDesignTokens.isDark
      ? const Color(0xFFF4F5F7)
      : const Color(0xFF141E29);
  static Color get textSecondary => AppDesignTokens.isDark
      ? const Color(0xFF9AA0AE)
      : const Color(0xFF44566A);
  static Color get textMuted => AppDesignTokens.isDark
      ? const Color(0xFF6F7585)
      : const Color(0xFF536276);
  static Color get rateAgain => AppDesignTokens.isDark
      ? const Color(0xFF7A3030)
      : const Color(0xFFFCE1DF);
  static Color get rateHard => AppDesignTokens.isDark
      ? const Color(0xFF5C5230)
      : const Color(0xFFFFF0C8);
  static Color get rateGood => AppDesignTokens.isDark
      ? const Color(0xFF2F4A28)
      : const Color(0xFFDBF4E1);
  static Color get rateEasy => AppDesignTokens.isDark
      ? const Color(0xFF2E3A48)
      : const Color(0xFFDFEEFF);
  static Color get border => AppDesignTokens.isDark
      ? const Color(0xFF343845)
      : const Color(0xFFCBD5E1);

  static ButtonStyle get primaryButton => FilledButton.styleFrom(
    backgroundColor: lime,
    foregroundColor: Colors.white,
    disabledBackgroundColor: AppDesignTokens.softGray,
    disabledForegroundColor: textMuted,
    minimumSize: const Size(0, 52),
    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
    textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
  );

  static ButtonStyle get secondaryButton => FilledButton.styleFrom(
    backgroundColor: card,
    foregroundColor: textPrimary,
    minimumSize: const Size(0, 48),
    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
    textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: BorderSide(color: border),
    ),
  );
}
