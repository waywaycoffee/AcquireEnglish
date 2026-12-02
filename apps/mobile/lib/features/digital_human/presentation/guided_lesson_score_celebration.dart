import 'package:flutter/material.dart';

import '../../ai_tutor/presentation/companion_course_chrome.dart';
import '../../shared/audio/success_sfx.dart';

/// 1–3 star celebration after guided-lesson pronunciation scoring.
///
/// Reuses SuccessSfx (synthesized WAV, not APK media) + scenic celebrate card
/// matching approved `04_celebrate.png`. Teacher TTS is spoken by the caller.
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
    barrierColor: Colors.black.withValues(alpha: 0.55),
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
                child: CompanionGlassCard(
                  borderColor: CompanionCourseTokens.celebrateBorder,
                  borderWidth: 1.6,
                  padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          for (final double dx in <double>[-18, 0, 18])
                            Transform.translate(
                              offset: Offset(dx * 0.15, dx == 0 ? -4 : 2),
                              child: Icon(
                                Icons.star_rounded,
                                size: dx == 0 ? 18 : 14,
                                color: CompanionCourseTokens.star
                                    .withValues(alpha: 0.9),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        passed ? '太棒了！' : '继续加油！',
                        style: const TextStyle(
                          color: CompanionCourseTokens.text,
                          fontSize: 24,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: CompanionCourseTokens.mintCta,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '得分 ${score.round()}',
                          style: const TextStyle(
                            color: Color(0xFF102010),
                            fontSize: 14,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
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
                                  size: 44,
                                  color: i < stars
                                      ? CompanionCourseTokens.gold
                                      : CompanionCourseTokens.muted
                                          .withValues(alpha: 0.45),
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Text(
                        teacherLine,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: CompanionCourseTokens.muted,
                          fontSize: 14,
                          height: 1.4,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (stars >= 3) ...<Widget>[
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: CompanionCourseTokens.lavender
                                .withValues(alpha: 0.85),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: const Text(
                            '★ Super star!',
                            style: TextStyle(
                              color: Color(0xFF1A1230),
                              fontWeight: FontWeight.w900,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 18),
                      CompanionLimeButton(
                        label: '继续上课',
                        onPressed: () => Navigator.of(dialogContext).pop(),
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
