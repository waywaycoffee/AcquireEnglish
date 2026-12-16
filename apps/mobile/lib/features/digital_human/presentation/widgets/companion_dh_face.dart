import 'package:flutter/material.dart';

import '../../data/digital_human_catalog.dart';
import '../../domain/coach_animation_timeline.dart';
import '../../domain/face_grid_expression.dart';
import 'cartoon_coach_sprite.dart';
import 'coach_avatar_stage.dart';
import 'face_grid_avatar.dart';
import '../../domain/mia_speech.dart';
import 'mia_face.dart';

/// Compact companion face for circular stages (拍照识词 lobby / 精讲层 / 庆祝卡).
///
/// Prefers [FaceGridAvatar] when the persona has a face-grid pack; otherwise
/// falls back to the 3×3 atlas or still portrait.
class CompanionDhFace extends StatelessWidget {
  const CompanionDhFace({
    required this.persona,
    required this.motion,
    required this.viseme,
    this.cartoonEnabled = true,
    this.motionEnabled = true,
    this.motionScale = 1,
    this.blinkEnabled = true,
    this.blinkIntervalMin,
    this.blinkIntervalMax,
    this.frameCrossfade = true,
    this.useMidFrames = true,
    this.expressionOverride,
    this.fallbackIconSize = 36,
    this.speech,
    super.key,
  });

  final MiaSpeech? speech;
  final DigitalHumanPersona persona;
  final CoachMotion motion;
  final CoachViseme viseme;
  final bool cartoonEnabled;
  final bool motionEnabled;

  /// 微动作幅度倍数（系统"移除动画"时用 0.35 降幅而不是关掉）。
  final double motionScale;
  final bool blinkEnabled;
  final Duration? blinkIntervalMin;
  final Duration? blinkIntervalMax;
  final bool frameCrossfade;
  final bool useMidFrames;

  /// 直接指定表情（对错反馈用），优先于 [motion] 推出的状态表情。
  final FaceExpression? expressionOverride;
  final double fallbackIconSize;

  /// True when this face drives its own breathe/sway/nod (no outer pulse scale).
  bool get usesInternalMotion {
    return resolveFaceGridChar(
          faceGridChar: persona.id,
          imageAsset: persona.assetPath,
          spriteAsset: persona.motionAtlasPath,
        ) !=
        null;
  }

  @override
  Widget build(BuildContext context) {
    final String? gridChar = resolveFaceGridChar(
      faceGridChar: persona.id,
      imageAsset: persona.assetPath,
      spriteAsset: persona.motionAtlasPath,
    );
    if (gridChar != null) {
      final fallbackFace = ColoredBox(
        color: const Color(0xFFEDE9E4),
        child: FaceGridAvatar(
          key: ValueKey<String>('face-grid-$gridChar'),
          char: gridChar,
          motion: motion,
          viseme: viseme,
          fallbackAsset: persona.assetPath,
          motionEnabled: motionEnabled,
          motionScale: motionScale,
          blinkEnabled: blinkEnabled,
          blinkIntervalMin:
              blinkIntervalMin ?? const Duration(milliseconds: 3500),
          blinkIntervalMax:
              blinkIntervalMax ?? const Duration(milliseconds: 6500),
          frameCrossfade: frameCrossfade,
          useMidFrames: useMidFrames,
          expressionOverride: expressionOverride,
        ),
      );
      return MiaFace.forSpeaker(
        context: context,
        personaId: gridChar,
        motion: motion,
        speech: speech,
        mouth: viseme,
        expressionOverride: expressionOverride,
        enabled: motionEnabled && blinkEnabled && motionScale > 0,
        motionScale: motionScale,
        fallback: fallbackFace,
      );
    }
    if (cartoonEnabled && persona.hasMotionAtlas) {
      return ColoredBox(
        color: const Color(0xFF18122A),
        child: CartoonCoachSprite(
          asset: persona.motionAtlasPath!,
          motion: motion,
          mouth: viseme,
          phase: 0,
        ),
      );
    }
    return Image.asset(
      persona.assetPath,
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => ColoredBox(
        color: const Color(0xFF3A2F5C),
        child: Icon(
          Icons.face_retouching_natural_rounded,
          color: Colors.white.withValues(alpha: 0.9),
          size: fallbackIconSize,
        ),
      ),
    );
  }
}
