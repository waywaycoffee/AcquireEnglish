import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../domain/mia_speech.dart';
import '../../domain/mia_gestures.dart';
import '../../domain/face_grid_expression.dart';
import '../../domain/coach_animation_timeline.dart';

class MiaFace extends StatefulWidget {
  const MiaFace({
    super.key,
    required this.speech,
    required this.motion,
    required this.fallback,
  });
  final MiaSpeech speech;
  final CoachMotion motion;
  final Widget fallback;
  @override
  State<MiaFace> createState() => _MiaFaceState();
}

class _MiaFaceState extends State<MiaFace> with SingleTickerProviderStateMixin {
  late final AnimationController ticker = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 3600),
  );
  final gestures = MiaGestures();
  final images = <String, ui.Image>{};
  ui.FragmentShader? shader;
  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final program = await ui.FragmentProgram.fromAsset('shaders/mia.frag');
      final assets = <String, String>{
        'closed': 'face_demo_mouth0',
        'half': 'face_demo_mouth1',
        'wide': 'face_demo_mouth2',
        'blink': 'blink_demo',
        'smile': 'face_praise_mouth0',
        for (final key in [
          'ae',
          'ch',
          'dh',
          'f',
          'i',
          'l',
          'r',
          'sh',
          'th',
          'u',
          'v',
          'w',
        ])
          key: 'phoneme/$key',
      };
      await Future.wait(
        assets.entries.map((entry) async {
          final data = await rootBundle.load(
            'assets/img/digital_human/mia/${entry.value}.webp',
          );
          final codec = await ui.instantiateImageCodec(
            Uint8List.sublistView(data),
            targetWidth: 320,
          );
          try {
            final image = (await codec.getNextFrame()).image;
            if (mounted) {
              images[entry.key] = image;
            } else {
              image.dispose();
            }
          } finally {
            codec.dispose();
          }
        }),
      );
      if (!mounted) return;
      setState(() => shader = program.fragmentShader());
      ticker.repeat();
    } catch (e) {
      debugPrint('Mia animation unavailable: $e');
    }
  }

  @override
  void dispose() {
    ticker.dispose();
    shader?.dispose();
    for (final image in images.values) {
      image.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final program = shader;
    if (program == null || MediaQuery.disableAnimationsOf(context))
      return widget.fallback;
    return RepaintBoundary(
      child: CustomPaint(
        painter: _MiaPainter(
          program,
          images,
          ticker,
          widget.speech,
          widget.motion,
          gestures,
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _MiaPainter extends CustomPainter {
  _MiaPainter(
    this.shader,
    this.images,
    this.ticker,
    this.speech,
    this.motion,
    this.gestures,
  ) : super(repaint: ticker);
  final ui.FragmentShader shader;
  final Map<String, ui.Image> images;
  final AnimationController ticker;
  final MiaGestures gestures;
  final MiaSpeech speech;
  final CoachMotion motion;
  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final t = ticker.value * 3600;
    final active = speech.active;
    final pose = speech.current;
    final listening = !active && motion == CoachMotion.listening;
    final praise =
        motion == CoachMotion.encouraging ||
        motion == CoachMotion.celebrating ||
        (active && speech.praise);
    final phase = t % 8.3;
    final blink = math.min((phase - 2.51).abs(), (phase - 6.87).abs());
    final intent =
        active &&
            motion != CoachMotion.encouraging &&
            motion != CoachMotion.celebrating
        ? speech.praise
              ? FaceExpression.praise
              : speech.question
              ? FaceExpression.expect
              : FaceExpression.demo
        : faceExpressionFor(motion);
    final gesture = gestures.sample(t, intent);
    double opening(String k) => switch (k) {
      'closed' || 'smile' => 0,
      'wide' || 'ae' => 1,
      'i' => .2,
      _ => .44,
    };
    final values = <double>[
      size.width,
      size.height,
      t,
      listening ? 1 : 0,
      praise
          ? 0.94
          : listening
          ? 0.48
          : .15,
      active && speech.question
          ? 0.76
          : listening
          ? 0.41
          : motion == CoachMotion.thinking
          ? 0.32
          : .1,
      (1.4 - blink * 14).clamp(0.0, 1.0),
      opening(pose.a) * (1 - pose.mix) + opening(pose.b) * pose.mix,
      pose.mix,
      gesture.nod,
      gesture.tilt,
      gesture.turn,
      gesture.lean,
    ];
    for (int i = 0; i < values.length; i++) {
      shader.setFloat(i, values[i]);
    }
    final keys = [
      'closed',
      active ? pose.a : 'smile',
      active ? pose.b : 'smile',
      'blink',
      'smile',
    ];
    for (int i = 0; i < keys.length; i++) {
      shader.setImageSampler(i, images[keys[i]]!);
    }
    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(_MiaPainter old) =>
      old.motion != motion || old.speech != speech || old.shader != shader;
}
