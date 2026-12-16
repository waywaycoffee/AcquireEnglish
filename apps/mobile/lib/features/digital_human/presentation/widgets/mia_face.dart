import 'dart:async';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../domain/coach_animation_timeline.dart';
import '../../domain/face_grid_expression.dart';
import '../../domain/mia_body.dart';
import '../../domain/mia_expression.dart';
import '../../domain/mia_gestures.dart';
import '../../domain/mia_hair.dart';
import '../../domain/mia_speech.dart';
import '../../domain/semantic_motion.dart';
import 'mia_arm.dart';

// Centers in each original 720x720 portrait. Each role samples only its own
// assets. An uncalibrated pack uses FaceGridAvatar until it has landmarks.
typedef _FaceAnchors = ({Offset left, Offset right, Offset mouth});

const _anchors = <String, _FaceAnchors>{
  'adrian': (
    left: Offset(311, 225),
    right: Offset(436, 230),
    mouth: Offset(374, 385),
  ),
  'alexander': (
    left: Offset(290, 231),
    right: Offset(413, 224),
    mouth: Offset(357, 378),
  ),
  'arun': (
    left: Offset(278, 273),
    right: Offset(413, 271),
    mouth: Offset(348, 397),
  ),
  'emma': (
    left: Offset(280, 248),
    right: Offset(425, 249),
    mouth: Offset(352, 374),
  ),
  'finley': (
    left: Offset(294, 289),
    right: Offset(434, 296),
    mouth: Offset(366, 423),
  ),
  'ivy': (
    left: Offset(303, 236),
    right: Offset(419, 225),
    mouth: Offset(371, 374),
  ),
  'james': (
    left: Offset(280, 253),
    right: Offset(430, 247),
    mouth: Offset(353, 397),
  ),
  'leo': (
    left: Offset(282, 250),
    right: Offset(428, 248),
    mouth: Offset(351, 382),
  ),
  'luna': (
    left: Offset(287, 276),
    right: Offset(445, 276),
    mouth: Offset(361, 391),
  ),
  'mia': (
    left: Offset(291, 278),
    right: Offset(412, 270),
    mouth: Offset(356, 422),
  ),
  'miles': (
    left: Offset(286, 266),
    right: Offset(441, 266),
    mouth: Offset(363, 381),
  ),
  'nora': (
    left: Offset(294, 266),
    right: Offset(420, 265),
    mouth: Offset(359, 394),
  ),
  'olivia': (
    left: Offset(311, 248),
    right: Offset(428, 245),
    mouth: Offset(373, 374),
  ),
  'ruby': (
    left: Offset(292, 268),
    right: Offset(431, 256),
    mouth: Offset(378, 404),
  ),
  'ryan': (
    left: Offset(316, 241),
    right: Offset(438, 243),
    mouth: Offset(372, 393),
  ),
  'sophie': (
    left: Offset(299, 260),
    right: Offset(432, 256),
    mouth: Offset(380, 405),
  ),
};

class MiaFace extends StatefulWidget {
  const MiaFace({
    super.key,
    required this.speech,
    required this.motion,
    required this.fallback,
    this.personaId = 'mia',
    this.expressionOverride,
    this.motionScale = 1,
    this.mouth = CoachViseme.closed,
  });
  final MiaSpeech speech;
  final CoachMotion motion;
  final Widget fallback;
  final String personaId;
  final double motionScale;
  final FaceExpression? expressionOverride;
  final CoachViseme mouth;

  static Widget forSpeaker({
    required BuildContext context,
    required String personaId,
    required MiaSpeech? speech,
    required CoachMotion motion,
    required CoachViseme mouth,
    required Widget fallback,
    FaceExpression? expressionOverride,
    bool enabled = true,
    double motionScale = 1,
  }) {
    if (!enabled ||
        speech == null ||
        !_anchors.containsKey(personaId) ||
        MediaQuery.disableAnimationsOf(context))
      return fallback;
    // Match the resting portrait to the live stage during shader warm-up.
    // The timeline drives face and hands on one clock.
    return MiaFace(
      key: ValueKey('speech-face-$personaId'),
      speech: speech,
      personaId: personaId,
      motionScale: motionScale,
      mouth: mouth,
      motion: motion,
      expressionOverride: expressionOverride,
      fallback: personaId == 'mia'
          ? Image.asset(
              'assets/img/digital_human/mia/teacher_waist.webp',
              fit: BoxFit.contain,
              alignment: Alignment.bottomCenter,
              errorBuilder: (_, __, ___) => fallback,
            )
          : fallback,
    );
  }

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
  final MiaBodyRig _body = MiaBodyRig();
  final MiaHairRig _hair = MiaHairRig();
  final MiaArmLayer _arms = MiaArmLayer();
  @override
  void initState() {
    super.initState();
    if (_anchors.containsKey(widget.personaId)) unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final id = widget.personaId;
      final program = await ui.FragmentProgram.fromAsset('shaders/mia.frag');
      final assets = <String, String>{
        if (id == 'mia') 'portrait': 'teacher_studio',
        'closed': 'face_demo_mouth0',
        if (id == 'mia') 'half': 'face_demo_mouth1',
        if (id == 'mia') 'wide': 'face_demo_mouth2',
        'blink': 'blink_demo',
        'smile': 'face_praise_mouth0',
        if (!widget.speech.phoneCall)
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
            'assets/img/digital_human/$id/${entry.value}.webp',
          );
          final codec = await ui.instantiateImageCodec(
            Uint8List.sublistView(data),
            // Live calls need only six images. Keep those at native resolution
            // on a full-height phone, especially the eyelids and hairline.
            targetWidth: widget.speech.phoneCall
                ? null
                : entry.key == 'portrait'
                ? 768
                : 320,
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
    _arms.dispose();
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
          _body,
          _hair,
          _arms,
          _anchors[widget.personaId]!,
          widget.personaId == 'mia',
          widget.motionScale,
          widget.expressionOverride,
          widget.mouth,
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
    this.rig,
    this.hair,
    this.arms,
    this.anchors,
    this.isMia,
    this.motionScale,
    this.expressionHint,
    this.mouth,
  ) : super(repaint: ticker);
  final ui.FragmentShader shader;
  final Map<String, ui.Image> images;
  final AnimationController ticker;
  final MiaSpeech speech;
  final CoachMotion motion;
  final MiaExpression expression;
  final MiaGestures gestures;
  final MiaBodyRig rig;
  final MiaHairRig hair;
  final MiaArmLayer arms;
  final _FaceAnchors anchors;
  final bool isMia;
  final double motionScale;
  final FaceExpression? expressionHint;
  final CoachViseme mouth;
  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final t = (ticker.lastElapsedDuration?.inMicroseconds ?? 0) / 1e6;
    // A live stream may have only coarse visemes and no position samples.
    // Once a real playback clock starts, its own pauses always win.
    final timed = speech.active;
    final coarse = !speech.started && mouth != CoachViseme.closed;
    final active = timed || coarse;
    final shape = switch (mouth) {
      CoachViseme.closed => 'closed',
      CoachViseme.teeth => 'i',
      CoachViseme.rounded => 'u',
      CoachViseme.open => 'half',
      CoachViseme.wide => 'wide',
    };
    final pose = coarse ? (a: shape, b: shape, mix: 0.0) : speech.current;
    final praise =
        motion == CoachMotion.encouraging ||
        motion == CoachMotion.celebrating ||
        expressionHint == FaceExpression.praise ||
        (timed && speech.praise);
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
      question:
          active &&
          (speech.question || expressionHint == FaceExpression.expect),
    );
    final semantic = timed ? speech.currentAction : null;
    final intent = switch (motion) {
      CoachMotion.celebrating ||
      CoachMotion.encouraging => faceExpressionFor(motion),
      _
          when semantic != null &&
              (expressionHint == null ||
                  expressionHint == FaceExpression.demo) =>
        motionExpression(semantic),
      _ =>
        expressionHint ??
            switch (motion) {
              CoachMotion.encouraging ||
              CoachMotion.celebrating => faceExpressionFor(motion),
              _ when !active => faceExpressionFor(motion),
              _ when speech.praise => FaceExpression.praise,
              _ when speech.question => FaceExpression.expect,
              _ => FaceExpression.demo,
            },
    };
    // Apply the host's amplitude to head and secondary motion, never
    // to the visemes or canvas. Both arms still use full-length bones.
    final gain = isMia ? motionScale.clamp(0.0, 1.0) : 1.0;
    final gesture = gestures.sample(
      t,
      intent,
      phoneCall: speech.phoneCall,
      motionScale: gain,
    );
    // Blend both cues into a single nod. While listening, favor the one-off
    // acknowledgement so a long answer doesn't trigger a nod on every loop.
    final weight = .7 * (1 - expression.attention);
    final reaction = expression.nod * gain * (speech.phoneCall ? .4 : 1.0);
    final nod = reaction + (gesture.nod - reaction) * weight;
    final MiaBodyFrame? body = isMia
        ? rig.sample(
            t,
            rig.cues.sample(
              t,
              turn: speech.turn,
              motion: motion,
              active: active,
              voiced: coarse || speech.articulating,
              question:
                  speech.question || expressionHint == FaceExpression.expect,
              praise: praise,
              semantic: semantic,
              phoneCall: speech.phoneCall,
            ),
            phoneCall: speech.phoneCall,
            motionScale: gain,
          )
        : null;
    final MiaHairPose? strands = body == null
        ? null
        : hair.sample(t, head: gesture, nod: nod, body: body);
    final Offset? leftPalm = body?.left.palm;
    final Offset? rightPalm = body?.right.palm;
    final List<double> values = <double>[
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
      anchors.left.dx,
      anchors.left.dy,
      anchors.right.dx,
      anchors.right.dy,
      anchors.mouth.dx,
      anchors.mouth.dy,
      isMia ? 1 : 0,
      body?.left.elbow.dx ?? 0,
      body?.left.elbow.dy ?? 0,
      body?.right.elbow.dx ?? 0,
      body?.right.elbow.dy ?? 0,
      body?.shift ?? 0,
      body?.lift ?? 0,
      body?.left.shoulder.dx ?? 0,
      body?.left.shoulder.dy ?? 0,
      body?.right.shoulder.dx ?? 0,
      body?.right.shoulder.dy ?? 0,
      body?.left.drape ?? 0,
      body?.right.drape ?? 0,
      body?.left.wrist.dx ?? 0,
      body?.left.wrist.dy ?? 0,
      leftPalm?.dx ?? 0,
      leftPalm?.dy ?? 0,
      body?.right.wrist.dx ?? 0,
      body?.right.wrist.dy ?? 0,
      rightPalm?.dx ?? 0,
      rightPalm?.dy ?? 0,
      strands?.left.dx ?? 0,
      strands?.left.dy ?? 0,
      strands?.right.dx ?? 0,
      strands?.right.dy ?? 0,
      strands?.middle.dx ?? 0,
      strands?.middle.dy ?? 0,
      strands?.tip.dx ?? 0,
      strands?.tip.dy ?? 0,
    ];
    for (int i = 0; i < values.length; i++) {
      shader.setFloat(i, values[i]);
    }
    // Some three-frame packs hardly open at level 2. Their own vowel
    // close-ups provide a much clearer open / half-open distinction.
    String lip(String shape) => isMia
        ? (images.containsKey(shape) ? shape : 'half')
        : switch (shape) {
            'wide' => 'ae',
            'half' => 'i',
            _ => shape,
          };
    final keys = [
      isMia ? 'portrait' : 'closed',
      active ? lip(pose.a) : 'closed',
      active ? lip(pose.b) : 'closed',
      'blink',
      'smile',
    ];
    for (int i = 0; i < keys.length; i++) {
      // Nearest-neighbour sampling makes even a slow breath jump between
      // adjacent pixels on the hairline, clothing and eyelid textures.
      shader.setImageSampler(
        i,
        images[keys[i]]!,
        filterQuality: ui.FilterQuality.low,
      );
    }
    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
    if (body != null) {
      arms.paint(canvas, size, body, images['portrait']!);
    }
  }

  @override
  bool shouldRepaint(_MiaPainter old) =>
      old.motion != motion ||
      old.motionScale != motionScale ||
      old.speech != speech ||
      old.shader != shader ||
      old.mouth != mouth ||
      old.expressionHint != expressionHint;
}
