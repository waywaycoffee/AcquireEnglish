import 'package:flutter/material.dart';

import '../../../shared/presentation/pad/app_design_tokens.dart';

/// Circular match score for shadowing / pronunciation sheets (参考图环形匹配分).
class ShadowingScoreRing extends StatelessWidget {
  const ShadowingScoreRing({
    required this.score,
    this.size = 96,
    this.strokeWidth = 8,
    super.key,
  });

  final int? score;
  final double size;
  final double strokeWidth;

  @override
  Widget build(BuildContext context) {
    final int display = score ?? 0;
    final double progress = (display / 100).clamp(0.0, 1.0);
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          SizedBox(
            width: size,
            height: size,
            child: CircularProgressIndicator(
              value: progress,
              strokeWidth: strokeWidth,
              backgroundColor: AppDesignTokens.softGray,
              color: AppDesignTokens.primaryBlue,
            ),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                score == null ? '—' : '$display',
                style: TextStyle(
                  fontSize: size * 0.28,
                  fontWeight: FontWeight.w800,
                  color: AppDesignTokens.textPrimary,
                  height: 1.1,
                ),
              ),
              Text(
                '匹配分',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: AppDesignTokens.textSecondary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}