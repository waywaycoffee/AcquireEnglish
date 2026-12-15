import 'dart:async';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../domain/coach_animation_timeline.dart';
import '../../domain/face_grid_expression.dart';
import '../../domain/mia_expression.dart';
import '../../domain/mia_gestures.dart';
import '../../domain/mia_speech.dart';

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
  final images = <String, ui.Image>{};
  ui.FragmentShader? shader;
  final _expression = MiaExpression();
  final _gestures = MiaGestures();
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
          _expression,
          _gestures,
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
    this.expression,
    this.gestures,
  ) : super(repaint: ticker);
  final ui.FragmentShader shader;
  final Map<String, ui.Image> images;
  final AnimationController ticker;
  final MiaSpeech speech;
  final CoachMotion motion;
  final MiaExpression expression;
  final MiaGestures gestures;
  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final t = (ticker.lastElapsedDuration?.inMicroseconds ?? 0) / 1e6;
    final active = speech.active;
    final pose = speech.current;
    final praise =
        motion == CoachMotion.encouraging ||
        motion == CoachMotion.celebrating ||
        (active && speech.praise);
    double opening(String k) => switch (k) {
      'closed' || 'smile' => 0,
      'wide' || 'ae' => 1,
      'i' => .2,
      _ => .44,
    };
    expression.update(
      t,
      motion,
      active: active,
      praise: praise,
      question: active && speech.question,
    );
    final intent = switch (motion) {
      CoachMotion.encouraging ||
      CoachMotion.celebrating => faceExpressionFor(motion),
      _ when !active => faceExpressionFor(motion),
      _ when speech.praise => FaceExpression.praise,
      _ when speech.question => FaceExpression.expect,
      _ => FaceExpression.demo,
    };
    final gesture = gestures.sample(t, intent);
    // Blend both cues into a single nod. While listening, favor the one-off
    // acknowledgement so a long answer doesn't trigger a nod on every loop.
    final weight = .7 * (1 - expression.attention);
    final nod = expression.nod + (gesture.nod - expression.nod) * weight;
    final values = <double>[
      size.width,
      size.height,
      t,
      expression.attention,
      expression.smile,
      expression.brow,
      expression.blink,
      opening(pose.a) * (1 - pose.mix) + opening(pose.b) * pose.mix,
      active ? pose.mix : 0,
      nod,
      expression.gazeX,
      expression.gazeY,
      expression.mouthSmile,
      gesture.tilt,
      gesture.turn,
      gesture.lean,
    ];
    for (int i = 0; i < values.length; i++) {
      shader.setFloat(i, values[i]);
    }
    final keys = [
      'closed',
      active ? pose.a : 'closed',
      active ? pose.b : 'closed',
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
