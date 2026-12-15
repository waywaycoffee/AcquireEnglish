import 'package:flutter/material.dart';

import '../../data/digital_human_catalog.dart';
import '../../domain/coach_animation_timeline.dart';
import 'cartoon_coach_sprite.dart';
import 'coach_avatar_stage.dart';
import 'face_grid_avatar.dart';
import '../../domain/mia_speech.dart';
import 'mia_face.dart';

/// Compact face for 伴读 / 拍照识词 circular stage (not the full oral coach stage).
///
/// Prefers [FaceGridAvatar] when the selected persona has a face-grid pack;
/// otherwise falls back to the 3×3 atlas or a still portrait.
class CompanionTutorFace extends StatelessWidget {
  const CompanionTutorFace({
    required this.persona,
    required this.useMotionPack,
    required this.motion,
    required this.mouth,
    this.reduceMotion = false,
    this.fallbackIconSize = 36,
    this.speech,
    super.key,
  });

  final MiaSpeech? speech;
  final DigitalHumanPersona persona;
  final bool useMotionPack;
  final CoachMotion motion;
  final CoachViseme mouth;
  final bool reduceMotion;
  final double fallbackIconSize;

  @override
  Widget build(BuildContext context) {
    final String? gridChar = resolveFaceGridChar(
      faceGridChar: persona.id,
      imageAsset: persona.assetPath,
      spriteAsset: persona.motionAtlasPath,
    );
    if (useMotionPack && gridChar != null) {
      final String? fallback =
          persona.motionAtlasPath ??
          ((persona.assetPath.trim().isNotEmpty) ? persona.assetPath : null);
      final fallbackFace = ColoredBox(
        color: const Color(0xFFEDE9E4),
        child: FaceGridAvatar(
          char: gridChar,
          motion: motion,
          viseme: mouth,
          fallbackAsset: fallback,
          motionScale: reduceMotion ? 0.35 : 1,
          blinkIntervalMin: reduceMotion
              ? const Duration(milliseconds: 6000)
              : const Duration(milliseconds: 3500),
          blinkIntervalMax: reduceMotion
              ? const Duration(milliseconds: 9000)
              : const Duration(milliseconds: 6500),
        ),
      );
      return MiaFace.forSpeaker(
        context: context,
        personaId: gridChar,
        motion: motion,
        speech: speech,
        mouth: mouth,
        enabled: !reduceMotion,
        fallback: fallbackFace,
      );
    }
    if (useMotionPack && persona.hasMotionAtlas) {
      return ColoredBox(
        color: const Color(0xFF18122A),
        child: CartoonCoachSprite(
          asset: persona.motionAtlasPath!,
          mouth: mouth,
          phase: 0,
          motion: motion,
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
