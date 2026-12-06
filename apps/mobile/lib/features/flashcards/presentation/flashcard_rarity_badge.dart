import 'package:flutter/material.dart';

import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../vocab/presentation/vocab_theme.dart';
import '../domain/flashcard_models.dart';

Color flashcardRarityColor(String rarity) {
  return switch (rarity) {
    'R' => VocabTheme.mastered,
    'SR' => const Color(0xFF9B7EDE),
    'SSR' => AppDesignTokens.yellow,
    'UR' => AppDesignTokens.primaryBlue,
    'GR' => const Color(0xFFFFB347),
    _ => VocabTheme.textMuted,
  };
}

/// Compact rarity chip for album rows / card corners.
class FlashcardRarityBadge extends StatelessWidget {
  const FlashcardRarityBadge({
    super.key,
    required this.rarity,
    this.compact = false,
  });

  final String rarity;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final Color tone = flashcardRarityColor(rarity);
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 6 : 8,
        vertical: compact ? 2 : 4,
      ),
      decoration: BoxDecoration(
        color: tone.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: tone.withValues(alpha: 0.45)),
      ),
      child: Text(
        rarity.rarityLabel,
        style: TextStyle(
          fontSize: compact ? 10 : 11,
          fontWeight: FontWeight.w900,
          color: tone,
        ),
      ),
    );
  }
}
