import 'package:flutter/material.dart';
import 'pad/app_design_tokens.dart';

/// Day/night roles shared by learning screens. Do not use onAction on tinted cards.
abstract final class LearningPalette {
  static Color get canvas => AppDesignTokens.isDark ? night : day;
  static const night = Color(0xFF101C26);
  static const day = Color(0xFFF4F7F7);
  static Color get panel =>
      AppDesignTokens.isDark ? const Color(0xFF1C2B38) : Colors.white;
  static Color get ink => AppDesignTokens.isDark
      ? const Color(0xFFF1F7F6)
      : const Color(0xFF162E36);
  static Color get muted => AppDesignTokens.isDark
      ? const Color(0xFFACBECA)
      : const Color(0xFF586F7B);
  static Color get line => AppDesignTokens.isDark
      ? const Color(0xFF344856)
      : const Color(0xFFDFE8EA);
  static Color get soft => AppDesignTokens.isDark
      ? const Color(0xFF163F40)
      : const Color(0xFFD6F4EC);
  static Color get accent => AppDesignTokens.isDark
      ? const Color(0xFF66E2C8)
      : const Color(0xFF006D60);
  static Color get onAction =>
      AppDesignTokens.isDark ? const Color(0xFF103435) : Colors.white;
}
