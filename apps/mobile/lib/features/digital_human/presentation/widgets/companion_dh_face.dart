import 'package:flutter/material.dart';

import '../../data/digital_human_catalog.dart';
import '../../domain/coach_animation_timeline.dart';
import 'cartoon_coach_sprite.dart';
import 'coach_avatar_stage.dart';
import 'face_grid_avatar.dart';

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
    this.blinkEnabled = true,
    this.frameCrossfade = true,
    this.fallbackIconSize = 36,
    super.key,
  });

  final DigitalHumanPersona persona;
  final CoachMotion motion;
  final CoachViseme viseme;
  final bool cartoonEnabled;
  final bool motionEnabled;
  final bool blinkEnabled;
  final bool frameCrossfade;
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
      return ColoredBox(
        color: const Color(0xFFEDE9E4),
        child: FaceGridAvatar(
          key: ValueKey<String>('face-grid-$gridChar'),
          char: gridChar,
          motion: motion,
          viseme: viseme,
          fallbackAsset: persona.motionAtlasPath ?? persona.assetPath,
          motionEnabled: motionEnabled,
          blinkEnabled: blinkEnabled,
          frameCrossfade: frameCrossfade,
        ),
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
