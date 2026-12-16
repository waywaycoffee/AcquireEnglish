import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../../domain/coach_animation_timeline.dart';
import '../../domain/face_grid_expression.dart';
import 'cartoon_coach_sprite.dart';
import 'face_grid_avatar.dart';
import '../../domain/mia_speech.dart';
import 'mia_face.dart';
import 'coach_landscape.dart';
import 'coach_portrait_frame.dart';

/// Characters that ship a face-grid pack under `assets/img/digital_human/<id>/`.
const Set<String> kFaceGridChars = <String>{
  'emma',
  'adrian',
  'alexander',
  'arun',
  'finley',
  'ivy',
  'james',
  'leo',
  'luna',
  'mia',
  'miles',
  'nora',
  'olivia',
  'ruby',
  'ryan',
  'sophie',
};

/// Resolve a face-grid char id from an explicit id or asset path.
String? resolveFaceGridChar({
  String? faceGridChar,
  String? imageAsset,
  String? spriteAsset,
}) {
  final String explicit = (faceGridChar ?? '').trim().toLowerCase();
  if (explicit.isNotEmpty) {
    return kFaceGridChars.contains(explicit) ? explicit : null;
  }
  final RegExp assetRe = RegExp(
    r'digital_human/([a-z]+)(?:-(?:live|cartoon))?\.(?:webp|png)$',
  );
  for (final String? path in <String?>[imageAsset, spriteAsset]) {
    final String raw = (path ?? '').trim();
    if (raw.isEmpty) continue;
    final RegExpMatch? m = assetRe.firstMatch(raw);
    if (m == null) continue;
    final String id = m.group(1)!;
    if (kFaceGridChars.contains(id)) return id;
  }
  return null;
}

/// Coach portrait with a status ring for speaking and listening.
class CoachAvatarStage extends StatelessWidget {
  const CoachAvatarStage({
    required this.pulse,
    required this.speaking,
    required this.listening,
    required this.label,
    this.imageAsset,
    this.spriteAsset,
    this.faceGridChar,
    this.encouraging = false,
    this.celebrating = false,
    this.thinking = false,
    this.displayName,
    this.mouth,
    this.expressionOverride,
    this.paused = false,
    this.immersive = false,
    this.speech,
    super.key,
  });

  final MiaSpeech? speech;
  final Animation<double> pulse;
  final bool speaking;
  final bool listening;
  final String label;
  final String? spriteAsset;
  final bool encouraging;
  final bool celebrating;
  final bool thinking;
  final String? imageAsset;
  final String? displayName;

  /// Optional persona id for face-grid packs (`emma`, `mia`, …).
  /// When null, inferred from [imageAsset] / [spriteAsset] when possible.
  final String? faceGridChar;

  /// Digital-human (cartoon atlas) mouth shape. When null and [speaking],
  /// a pulse-based open/wide/rounded cycle is used (never a closed hold).
  final CoachViseme? mouth;

  /// 状态机给出的表情（correct / aha / praise / empathy），优先于 motion 的派生表情。
  final FaceExpression? expressionOverride;
  final bool paused;

  /// Fill a call pane whose toolbar and captions are rendered by the host.
  final bool immersive;

  @override
  Widget build(BuildContext context) {
    final bool reduceMotion = paused || MediaQuery.disableAnimationsOf(context);
    final String? sprite = (spriteAsset ?? '').trim().isEmpty
        ? null
        : spriteAsset;
    final String? gridChar = resolveFaceGridChar(
      faceGridChar: faceGridChar,
      imageAsset: imageAsset,
      spriteAsset: spriteAsset,
    );
    // Prefer face-grid packs when available; otherwise keep 3×3 atlas.
    if (sprite != null || gridChar != null) {
      final CoachMotion motion = celebrating
          ? CoachMotion.celebrating
          : encouraging
          ? CoachMotion.encouraging
          : speaking
          ? CoachMotion.speaking
          : listening
          ? CoachMotion.listening
          : thinking
          ? CoachMotion.thinking
          : CoachMotion.idle;
      // FaceGridAvatar already does breathe/sway/nod; atlas path keeps stage pulse.
      final bool atlasBreath =
          gridChar == null && !reduceMotion && (speaking || listening);
      final bool pulseLips = speaking && mouth == null && !reduceMotion;
      if (immersive && gridChar == 'mia') {
        return _MiaStudio(
          speech: speech,
          motion: motion,
          mouth: mouth ?? CoachViseme.closed,
          expression: expressionOverride,
          pulse: pulseLips ? pulse : null,
          still: reduceMotion,
        );
      }
      final String? fallback = (imageAsset ?? '').trim().isNotEmpty
          ? imageAsset
          : sprite;
      return LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final width = constraints.hasBoundedWidth
              ? constraints.maxWidth
              : 320.0;
          final height = constraints.hasBoundedHeight
              ? constraints.maxHeight
              : 320.0;
          final bool showLabel =
              !immersive && label.trim().isNotEmpty && height >= 92;
          final dim = math.max(
            1.0,
            math.min(
              280.0,
              math.min(width * .67, height - (showLabel ? 58 : 24)),
            ),
          );

          Widget faceForMouth(CoachViseme lips) {
            final Widget face = gridChar != null
                ? FaceGridAvatar(
                    char: gridChar,
                    motion: motion,
                    viseme: lips,
                    motionEnabled: !reduceMotion,
                    blinkEnabled: !reduceMotion,
                    expressionOverride: expressionOverride,
                    fallbackAsset: fallback,
                    // 系统"移除动画"时只降幅，不整块关掉：全关会读成一张静态照片。
                    motionScale: reduceMotion ? 0.35 : 1,
                    blinkIntervalMin: reduceMotion
                        ? const Duration(milliseconds: 6000)
                        : const Duration(milliseconds: 3500),
                    blinkIntervalMax: reduceMotion
                        ? const Duration(milliseconds: 9000)
                        : const Duration(milliseconds: 6500),
                  )
                : CartoonCoachSprite(
                    asset: sprite!,
                    mouth: lips,
                    phase: 0,
                    motion: motion,
                  );
            final portrait = gridChar == null
                ? face
                : MiaFace.forSpeaker(
                    context: context,
                    personaId: gridChar,
                    motion: motion,
                    speech: speech,
                    mouth: lips,
                    fallback: face,
                    expressionOverride: expressionOverride,
                    enabled: !paused,
                  );
            final accent = listening
                ? const Color(0xff20af91)
                : speaking
                ? const Color(0xff169dda)
                : const Color(0xff689dca);
            return SizedBox.square(
              dimension: dim,
              child: CoachPortraitFrame(
                fullBody: gridChar == 'mia' && speech != null && !reduceMotion,
                inset: math.min(5, dim * .032),
                frame: BoxDecoration(
                  color: Colors.white.withValues(alpha: .94),
                  border: Border.all(
                    color: accent.withValues(alpha: .54),
                    width: 1.3,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: accent.withValues(alpha: .13),
                      spreadRadius: 5,
                    ),
                    const BoxShadow(
                      color: Color(0x240e5573),
                      offset: Offset(0, 6),
                      blurRadius: 18,
                    ),
                  ],
                ),
                faceColor: gridChar != null
                    ? const Color(0xFFEDE9E4)
                    : const Color(0xFF18122A),
                child: portrait,
              ),
            );
          }

          final CoachViseme staticMouth = paused
              ? CoachViseme.closed
              : mouth ?? (speaking ? CoachViseme.open : CoachViseme.closed);
          final Widget avatar = (atlasBreath || pulseLips)
              ? AnimatedBuilder(
                  animation: pulse,
                  builder: (BuildContext context, Widget? child) {
                    final double t = pulse.value;
                    final CoachViseme lips = pulseLips
                        ? coachApproxSpeakingMouth(t)
                        : staticMouth;
                    final Widget face = faceForMouth(lips);
                    if (!atlasBreath) {
                      return face;
                    }
                    final double scale = speaking
                        ? 1.0 + math.sin(t * math.pi * 2) * 0.012
                        : listening
                        ? 1.0 + math.sin(t * math.pi * 2) * 0.006
                        : 1.0;
                    return Transform.scale(scale: scale, child: face);
                  },
                )
              : faceForMouth(staticMouth);
          return Stack(
            fit: StackFit.expand,
            children: [
              const CoachLandscape(),
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    avatar,
                    if (showLabel) ...[
                      const SizedBox(height: 10),
                      _StageCaption(label),
                    ],
                  ],
                ),
              ),
            ],
          );
        },
      );
    }
    return AnimatedBuilder(
      animation: reduceMotion ? const AlwaysStoppedAnimation<double>(0) : pulse,
      builder: (BuildContext context, Widget? child) {
        final double t = reduceMotion ? 0 : pulse.value;
        final double bob = speaking
            ? math.sin(t * math.pi * 2) * 6
            : listening
            ? math.sin(t * math.pi * 2) * 3
            : math.sin(t * math.pi) * 2;
        final double scale = speaking
            ? 1.0 + math.sin(t * math.pi * 2) * 0.008
            : listening
            ? 1.0 + math.sin(t * math.pi * 2) * 0.005
            : 1.0;
        final double tilt = !reduceMotion && listening && !speaking
            ? math.sin(t * math.pi * 2) * 0.018
            : 0;
        return Stack(
          fit: StackFit.expand,
          children: <Widget>[
            const CoachLandscape(),
            Center(
              child: Transform.translate(
                offset: Offset(0, bob),
                child: Transform.rotate(
                  angle: tilt,
                  child: Transform.scale(scale: scale, child: child),
                ),
              ),
            ),
            if (!immersive && label.trim().isNotEmpty)
              Positioned(
                left: 12,
                right: 12,
                bottom: 8,
                child: Center(child: _StageCaption(label)),
              ),
          ],
        );
      },
      child: _AvatarDisc(
        speaking: speaking,
        listening: listening,
        pulse: pulse,
        imageAsset: imageAsset,
        displayName: displayName,
      ),
    );
  }
}

class _MiaStudio extends StatefulWidget {
  const _MiaStudio({
    required this.speech,
    required this.motion,
    required this.mouth,
    required this.expression,
    required this.pulse,
    required this.still,
  });

  final MiaSpeech? speech;
  final CoachMotion motion;
  final CoachViseme mouth;
  final FaceExpression? expression;
  final Animation<double>? pulse;
  final bool still;

  @override
  State<_MiaStudio> createState() => _MiaStudioState();
}

class _MiaStudioState extends State<_MiaStudio> {
  // Duplex audio has no word timeline. Keep the same portrait mounted and
  // let its viseme input drive the mouth through listening/speaking changes.
  late final MiaSpeech _untimed = MiaSpeech();

  static const RadialGradient _day = RadialGradient(
    center: Alignment(-.12, -.28),
    radius: 1.1,
    colors: <Color>[Color(0xfffff9ef), Color(0xffe7f1f2), Color(0xffb8d3d7)],
  );
  static const RadialGradient _night = RadialGradient(
    center: Alignment(-.12, -.28),
    radius: 1.1,
    colors: <Color>[Color(0xff577386), Color(0xff344c60), Color(0xff182e3d)],
  );

  @override
  Widget build(BuildContext context) {
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    final Widget still = Image.asset(
      'assets/img/digital_human/mia/teacher_waist.webp',
      fit: BoxFit.contain,
      alignment: Alignment.bottomCenter,
    );
    final Widget portrait = widget.still
        ? still
        : AnimatedBuilder(
            animation: widget.pulse ?? const AlwaysStoppedAnimation<double>(0),
            child: still,
            builder: (BuildContext context, Widget? child) {
              final Animation<double>? pulse = widget.pulse;
              return MiaFace(
                key: const ValueKey<String>('speech-face-mia'),
                speech: widget.speech ?? _untimed,
                motion: widget.motion,
                mouth: pulse == null
                    ? widget.mouth
                    : coachApproxSpeakingMouth(pulse.value),
                expressionOverride: widget.expression,
                fallback: child!,
              );
            },
          );
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints box) {
        // The shader and hand rig share a 1402-unit square. Keep 1140
        // units across for gestures in a regular portrait. On tall phones
        // allow a tighter crop at the elbows, keeping at least 1046 units.
        final Size pane = box.biggest;
        final double span = (pane.height * .89).clamp(
          pane.width * 1.23,
          pane.width * 1.34,
        );
        final double side = math.min(pane.height * .97, span);
        return Stack(
          fit: StackFit.expand,
          children: <Widget>[
            DecoratedBox(
              decoration: BoxDecoration(gradient: dark ? _night : _day),
            ),
            Positioned(
              left: (pane.width - side) * .5,
              bottom: 0,
              width: side,
              height: side,
              child: portrait,
            ),
          ],
        );
      },
    );
  }
}

class _AvatarDisc extends StatelessWidget {
  const _AvatarDisc({
    required this.speaking,
    required this.listening,
    required this.pulse,
    this.imageAsset,
    this.displayName,
  });

  final bool speaking;
  final bool listening;
  final Animation<double> pulse;
  final String? imageAsset;
  final String? displayName;

  @override
  Widget build(BuildContext context) {
    final Color ring = speaking
        ? const Color(0xFF7C9CFF)
        : listening
        ? const Color(0xFF6EE7B7)
        : const Color(0xFF9B8EC4);
    final String asset = (imageAsset ?? '').trim();
    return AnimatedBuilder(
      animation: pulse,
      builder: (BuildContext context, Widget? child) {
        final double glow = 18 + pulse.value * (speaking ? 22 : 10);
        return Container(
          width: 196,
          height: 196,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: ring.withValues(alpha: 0.95), width: 3.5),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: ring.withValues(alpha: 0.35),
                blurRadius: glow,
                spreadRadius: speaking ? 4 : 1,
              ),
            ],
          ),
          child: child,
        );
      },
      child: ClipOval(
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            if (asset.isNotEmpty)
              Image.asset(
                asset,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) =>
                    _FallbackFace(displayName: displayName),
              )
            else
              _FallbackFace(displayName: displayName),
          ],
        ),
      ),
    );
  }
}

class _FallbackFace extends StatelessWidget {
  const _FallbackFace({this.displayName});

  final String? displayName;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: const Color(0xFF3A2F5C),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              Icons.face_retouching_natural_rounded,
              size: 72,
              color: Colors.white.withValues(alpha: 0.92),
            ),
            if ((displayName ?? '').trim().isNotEmpty) ...<Widget>[
              const SizedBox(height: 6),
              Text(
                displayName!.trim(),
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _StageCaption extends StatelessWidget {
  const _StageCaption(this.label);
  final String label;
  @override
  Widget build(BuildContext context) {
    final night = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      constraints: const BoxConstraints(maxHeight: 32),
      decoration: BoxDecoration(
        color: night ? const Color(0xec1b3346) : const Color(0xedffffff),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: night ? Colors.white : const Color(0xff154768),
          fontSize: 13,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
