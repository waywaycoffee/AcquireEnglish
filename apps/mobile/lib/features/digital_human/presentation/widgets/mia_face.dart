import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../domain/mia_speech.dart';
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
  final images = <String, ui.Image>{};
  ui.FragmentShader? shader;
  final _expression = _Expression();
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
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
}

// Retain expression state when a new viseme rebuilds the parent.
class _Expression {
  double last = 0, attention = 0, smile = .15, brow = .1, nod = 0, rest = 1;
  void update(
    double t,
    bool active,
    bool listening,
    bool praise,
    bool question,
    bool thinking,
    double beat,
  ) {
    final dt = (t - last).clamp(0.0, .08);
    last = t;
    final rate = 1 - math.exp(-dt / .115);
    attention += ((listening ? 1 : 0) - attention) * rate;
    smile +=
        ((praise
                ? 0.94
                : listening
                ? 0.48
                : .15) -
            smile) *
        rate;
    brow +=
        ((question
                ? 0.76
                : listening
                ? 0.41
                : thinking
                ? 0.32
                : .1) -
            brow) *
        rate;
    nod +=
        (beat *
                (praise
                    ? 1
                    : listening
                    ? 0.46
                    : .12) -
            nod) *
        rate;
    rest = active ? 0 : math.min(1, rest + dt / .24);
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
  ) : super(repaint: ticker);
  final ui.FragmentShader shader;
  final Map<String, ui.Image> images;
  final AnimationController ticker;
  final MiaSpeech speech;
  final CoachMotion motion;
  final _Expression expression;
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
    final nod = math.exp(-math.pow((t % 3.6 - 1.43) / .21, 2));
    double opening(String k) => switch (k) {
      'closed' || 'smile' => 0,
      'wide' || 'ae' => 1,
      'i' => .2,
      _ => .44,
    };
    expression.update(
      t,
      active,
      listening,
      praise,
      active && speech.question,
      motion == CoachMotion.thinking,
      nod,
    );
    final values = <double>[
      size.width,
      size.height,
      t,
      expression.attention,
      expression.smile,
      expression.brow,
      (1.4 - blink * 14).clamp(0.0, 1.0),
      opening(pose.a) * (1 - pose.mix) + opening(pose.b) * pose.mix,
      active ? pose.mix : expression.rest,
      expression.nod,
    ];
    for (int i = 0; i < values.length; i++) {
      shader.setFloat(i, values[i]);
    }
    final keys = [
      'closed',
      active ? pose.a : 'closed',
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
