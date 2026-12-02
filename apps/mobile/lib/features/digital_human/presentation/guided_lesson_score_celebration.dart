import 'package:flutter/material.dart';

import '../../shared/audio/success_sfx.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';

/// 1–3 star celebration after guided-lesson pronunciation scoring.
///
/// Reuses SuccessSfx (synthesized WAV, not APK media) + a dark-token dialog
/// similar to badge unlock / oral-coach praise moments.
Future<void> showGuidedLessonScoreCelebration(
  BuildContext context, {
  required double score,
  required bool passed,
  required String teacherLine,
  String? teacherAsset,
}) async {
  final int stars = score >= 85
      ? 3
      : score >= 70
          ? 2
          : 1;
  playSuccessSfx(
    stars >= 3
        ? SuccessSfxKind.fanfare
        : stars == 2
            ? SuccessSfxKind.complete
            : SuccessSfxKind.reward,
  );
  await showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'score-celebration',
    barrierColor: Colors.black.withValues(alpha: 0.72),
    transitionDuration: const Duration(milliseconds: 260),
    pageBuilder: (
      BuildContext dialogContext,
      Animation<double> animation,
      Animation<double> secondaryAnimation,
    ) {
      return SafeArea(
        child: Center(
          child: ScaleTransition(
            scale: CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutBack,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 340),
              child: Material(
                color: Colors.transparent,
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 24),
                  padding: const EdgeInsets.fromLTRB(22, 26, 22, 18),
                  decoration: BoxDecoration(
                    color: AppDesignTokens.appWhite,
                    borderRadius: BorderRadius.circular(28),
                    border: Border.all(
                      color: AppDesignTokens.brandGreen.withValues(alpha: 0.45),
                    ),
                    boxShadow: AppDesignTokens.toyCardShadow,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      if (teacherAsset != null && teacherAsset.isNotEmpty)
                        ClipOval(
                          child: Image.asset(
                            teacherAsset,
                            width: 72,
                            height: 72,
                            fit: BoxFit.cover,
                            errorBuilder: (
                              BuildContext context,
                              Object error,
                              StackTrace? st,
                            ) {
                              return CircleAvatar(
                                radius: 36,
                                backgroundColor: AppDesignTokens.navAccentSoft,
                                child: Icon(
                                  Icons.sentiment_satisfied_alt_rounded,
                                  color: AppDesignTokens.navAccent,
                                  size: 36,
                                ),
                              );
                            },
                          ),
                        )
                      else
                        Icon(
                          Icons.sentiment_satisfied_alt_rounded,
                          size: 56,
                          color: AppDesignTokens.brandGreen,
                        ),
                      const SizedBox(height: 12),
                      Text(
                        passed ? '太棒了！' : '继续加油！',
                        style: TextStyle(
                          color: AppDesignTokens.textPrimary,
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '得分 ${score.round()}',
                        style: TextStyle(
                          color: AppDesignTokens.brandGreenDark,
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          for (int i = 0; i < 3; i++)
                            Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 4),
                              child: Transform.rotate(
                                angle: (i - 1) * 0.08,
                                child: Icon(
                                  i < stars
                                      ? Icons.star_rounded
                                      : Icons.star_outline_rounded,
                                  size: 42,
                                  color: i < stars
                                      ? const Color(0xFFFFC857)
                                      : AppDesignTokens.borderGray,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Text(
                        teacherLine,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: AppDesignTokens.textSecondary,
                          fontSize: 14,
                          height: 1.4,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 18),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: () =>
                              Navigator.of(dialogContext).pop(),
                          style: FilledButton.styleFrom(
                            backgroundColor: AppDesignTokens.brandGreen,
                            foregroundColor: AppDesignTokens.onAccent,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: const Text(
                            '继续上课',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
    transitionBuilder: (
      BuildContext context,
      Animation<double> animation,
      Animation<double> secondaryAnimation,
      Widget child,
    ) {
      return FadeTransition(
        opacity: animation,
        child: child,
      );
    },
  );
}
