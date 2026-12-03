import 'package:flutter/material.dart';

import '../../ai_tutor/presentation/companion_course_chrome.dart';
import '../../shared/audio/success_sfx.dart';
import '../data/digital_human_catalog.dart';
import '../domain/coach_animation_timeline.dart';
import 'widgets/cartoon_coach_sprite.dart';
import 'widgets/companion_dh_face.dart';

/// 1–3 star celebration after guided-lesson pronunciation scoring.
///
/// Reuses SuccessSfx (synthesized WAV, not APK media) + scenic celebrate card
/// matching approved `04_celebrate.png`. Teacher TTS is spoken by the caller.
///
/// Prefer [persona] so face-grid packs can show celebrate / encourage. Legacy
/// [cartoonAsset] / [teacherAsset] remain for older callers.
Future<void> showGuidedLessonScoreCelebration(
  BuildContext context, {
  required double score,
  required bool passed,
  required String teacherLine,
  DigitalHumanPersona? persona,
  bool cartoonEnabled = true,
  String? teacherAsset,
  String? cartoonAsset,
  CoachMotion? reactionMotion,
}) async {
  final int stars = guidedLessonScoreStars(score);
  final CoachMotion motion =
      reactionMotion ?? coachFollowReadReactionMotion(passed: passed);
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
      final DigitalHumanPersona? facePersona = persona;
      final String? cartoon = (cartoonAsset ?? '').trim();
      final String? portrait = (teacherAsset ?? '').trim();
      return SafeArea(
        child: Center(
          child: ScaleTransition(
            scale: CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutBack,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 340, maxHeight: 560),
              child: Material(
                color: Colors.transparent,
                child: CompanionGlassCard(
                  borderColor: CompanionCourseTokens.celebrateBorder,
                  borderWidth: 1.6,
                  padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        if (facePersona != null) ...<Widget>[
                          SizedBox(
                            width: 72,
                            height: 72,
                            child: ClipOval(
                              child: CompanionDhFace(
                                persona: facePersona,
                                motion: motion,
                                viseme: CoachViseme.closed,
                                cartoonEnabled: cartoonEnabled,
                                motionEnabled: false,
                                blinkEnabled: false,
                                fallbackIconSize: 32,
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                        ] else if (cartoon != null && cartoon.isNotEmpty) ...<Widget>[
                          SizedBox(
                            width: 72,
                            height: 72,
                            child: ClipOval(
                              child: ColoredBox(
                                color: const Color(0xFF18122A),
                                child: CartoonCoachSprite(
                                  asset: cartoon,
                                  motion: motion,
                                  mouth: CoachViseme.closed,
                                  phase: 0,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                        ] else if (portrait != null &&
                            portrait.isNotEmpty) ...<Widget>[
                          ClipOval(
                            child: Image.asset(
                              portrait,
                              width: 64,
                              height: 64,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) =>
                                  const SizedBox.shrink(),
                            ),
                          ),
                          const SizedBox(height: 8),
                        ],
                        Text(
                          passed ? '太棒了！' : '继续加油！',
                          style: const TextStyle(
                            color: CompanionCourseTokens.text,
                            fontSize: 22,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: CompanionCourseTokens.mintCta,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '得分 ${score.round()}',
                            style: const TextStyle(
                              color: Color(0xFF102010),
                              fontSize: 13,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: <Widget>[
                            for (int i = 0; i < 3; i++)
                              Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 3),
                                child: Icon(
                                  i < stars
                                      ? Icons.star_rounded
                                      : Icons.star_outline_rounded,
                                  size: 36,
                                  color: i < stars
                                      ? CompanionCourseTokens.gold
                                      : CompanionCourseTokens.muted
                                          .withValues(alpha: 0.45),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(
                          teacherLine,
                          textAlign: TextAlign.center,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: CompanionCourseTokens.muted,
                            fontSize: 13,
                            height: 1.35,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (stars >= 3) ...<Widget>[
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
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
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 14),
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

/// Star count shared by celebration UI and score→pose mapping helpers.
int guidedLessonScoreStars(double score) {
  if (score >= 85) return 3;
  if (score >= 70) return 2;
  return 1;
}
