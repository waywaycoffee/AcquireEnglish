import 'package:flutter/material.dart';

import '../../shared/presentation/pad/app_design_tokens.dart';
import 'word_guard_play_screen.dart';

/// Opens the post-learning / review mini-game (no cultivation).
Future<void> openWordGuardMiniGame(BuildContext context) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => const WordGuardPlayScreen(miniMode: true),
    ),
  );
}

/// Prominent CTA used on今日学习完成 / 复习结束 surfaces.
class WordGuardMiniCta extends StatelessWidget {
  const WordGuardMiniCta({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    return FilledButton(
      onPressed: () => openWordGuardMiniGame(context),
      style: FilledButton.styleFrom(
        backgroundColor: AppDesignTokens.brandGreen,
        foregroundColor: Colors.white,
        minimumSize: Size.fromHeight(compact ? 48 : 56),
        textStyle: TextStyle(
          fontSize: compact ? 17 : 20,
          fontWeight: FontWeight.w900,
        ),
      ),
      child: const Text('玩一局单词守卫'),
    );
  }
}
