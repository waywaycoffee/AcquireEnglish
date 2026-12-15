import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../domain/semantic_motion.dart';
import '../../domain/mia_speech.dart';
import '../../domain/coach_animation_timeline.dart';

/// Local coordinates relative to the collar. The two wrists and spine share
/// the same clock, including when the learner interrupts a gesture.
typedef _Pose = ({Offset left, Offset right, double tilt, double dip});
_Pose _pose(
  double x,
  double y,
  double u,
  double v, [
  double tilt = 0,
  double dip = 0,
]) => (left: Offset(x, y), right: Offset(u, v), tilt: tilt, dip: dip);
final _rest = _pose(-30, 30, 30, 30);
final _scores = <StageAction, List<_Pose>>{
  StageAction.wash: [
    _pose(-8, 18, 5, 20, 0, 3),
    _pose(4, 16, -8, 21, -.08, 5),
    _pose(-8, 20, 6, 16, .08, 3),
    _pose(5, 16, -7, 20, -.06, 5),
  ],
  StageAction.eat: [
    _pose(-15, 25, 21, 19),
    _pose(-12, 21, 18, 11),
    _pose(-13, 20, 8, -3, .12, 5),
    _pose(-13, 20, 25, 17),
  ],
  StageAction.photo: [
    _pose(-16, 17, 16, 17),
    _pose(-18, 0, 18, 0),
    _pose(-19, -7, 19, -7, 0, 5),
    _pose(-17, 4, 17, 4),
  ],
  StageAction.think: [
    _pose(-9, 22, 25, 8),
    _pose(-6, 20, 9, 0, -.15),
    _pose(-6, 19, 5, -2, -.19, 4),
    _pose(-16, 17, 37, -18, .08),
  ],
  StageAction.drink: [
    _pose(-29, 22, 35, 20),
    _pose(-28, 22, 19, -3),
    _pose(-25, 18, 17, -7, -.15),
    _pose(-30, 25, 30, 16),
  ],
  StageAction.walk: [
    _pose(-38, 5, 21, 32, .1),
    _pose(-21, 32, 38, 5, -.1, -4),
    _pose(-38, 5, 21, 32, .1),
    _pose(-21, 32, 38, 5, -.1, -4),
  ],
  StageAction.point: [
    _pose(-26, 24, 32, 4),
    _pose(-28, 21, 58, -12, .17),
    _pose(-27, 23, 50, -6, .09),
    _pose(-26, 20, 58, -12, .17),
  ],
  StageAction.shiver: [
    _pose(8, 11, -8, 14, -.1, 4),
    _pose(12, 15, -12, 8, .1, 1),
    _pose(8, 11, -8, 14, -.1, 4),
    _pose(12, 15, -12, 8, .1, 1),
  ],
  StageAction.time: [
    _pose(-10, 20, 15, 20),
    _pose(0, 15, 7, 8, -.2, 6),
    _pose(0, 15, 4, 12, -.15, 5),
    _pose(0, 15, 12, 6, -.18, 6),
  ],
  StageAction.open: [
    _pose(-7, 16, 7, 16),
    _pose(-25, 13, 25, 13),
    _pose(-52, 4, 52, 4, 0, -3),
    _pose(-50, 5, 50, 5),
  ],
  StageAction.lift: [
    _pose(-32, 22, 40, 39, .26, 10),
    _pose(-35, 16, 40, 18, .14, 5),
    _pose(-31, 26, 44, -14, -.09),
    _pose(-28, 26, 40, -10),
  ],
  StageAction.drive: [
    _pose(-19, 7, 19, 7),
    _pose(-16, 17, 16, -3, .12),
    _pose(-16, -3, 16, 17, -.12),
    _pose(-19, 7, 19, 7),
  ],
  StageAction.search: [
    _pose(-30, 18, 30, -30),
    _pose(-38, 22, 25, -40, -.22),
    _pose(-32, 20, 38, -34, .23),
    _pose(-30, 20, 34, -26, .12),
  ],
  StageAction.listen: [
    _pose(-31, 20, 38, -5),
    _pose(-35, 22, 34, -22, .18, 3),
    _pose(-40, 20, 34, -21, .23, 5),
    _pose(-32, 23, 35, -18, .14),
  ],
  StageAction.read: [
    _pose(-35, 20, 35, 20),
    _pose(-23, 15, 23, 15, 0, 6),
    _pose(-24, 12, 22, 14, -.09, 5),
    _pose(-23, 14, 23, 14, .08, 3),
  ],
  StageAction.sleep: [
    _pose(-13, 14, 26, 10),
    _pose(19, 5, 29, 0, .25, 6),
    _pose(23, 2, 30, -2, .36, 8),
    _pose(23, 2, 30, -2, .34, 7),
  ],
  StageAction.welcome: [
    _pose(-30, 26, 45, -20),
    _pose(-31, 24, 34, -31, -.10),
    _pose(-37, 20, 55, -17, .12),
    _pose(-31, 24, 35, -30, -.10),
  ],
  StageAction.explain: [
    _pose(-40, 8, 29, 22),
    _pose(-46, 1, 35, 18, -.12),
    _pose(-29, 16, 47, -7, .12),
    _pose(-38, 12, 45, 1),
  ],
  StageAction.cheer: [
    _pose(-25, 18, 25, 18, 0, 6),
    _pose(-43, -31, 43, -31, 0, -6),
    _pose(-36, -16, 36, -16, -.1),
    _pose(-43, -31, 43, -31, .08, -6),
  ],
  StageAction.support: [
    _pose(-9, 9, 30, 21),
    _pose(-6, 8, 42, 4, -.12, 4),
    _pose(-8, 8, 45, -6, .10),
    _pose(-7, 9, 42, 2, 0, 4),
  ],
};
_Pose _mix(_Pose a, _Pose b, double t) => (
  left: Offset.lerp(a.left, b.left, t)!,
  right: Offset.lerp(a.right, b.right, t)!,
  tilt: a.tilt + (b.tilt - a.tilt) * t,
  dip: a.dip + (b.dip - a.dip) * t,
);
// Pass smoothly through intermediate keys without overshooting the authored
// wrist positions. Reverse direction at an extremum with zero velocity.
double _curve(double a, double b, double c, double d, double t) {
  double tangent(double x, double y) => x * y <= 0 ? 0 : 2 * x * y / (x + y);
  final double u = 1 - t;
  return b +
      (c - b) * t * t * (3 - 2 * t) +
      u * t * (u * tangent(b - a, c - b) - t * tangent(c - b, d - c));
}

_Pose _sample(StageAction action, double t, _Pose start, bool resting) {
  if (resting) return _mix(start, _rest, t * t * (3 - 2 * t));
  final frames = _scores[action]!;
  final double f = t * 5;
  final int i = f.floor().clamp(0, 4);
  _Pose key(int j) => j < 0
      ? start
      : j >= frames.length
      ? _rest
      : frames[j];
  final _Pose a = key(i - 2), b = key(i - 1), c = key(i), d = key(i + 1);
  final double x = f - i;
  Offset wrist(Offset a, Offset b, Offset c, Offset d) => Offset(
    _curve(a.dx, b.dx, c.dx, d.dx, x),
    _curve(a.dy, b.dy, c.dy, d.dy, x),
  );
  return (
    left: wrist(a.left, b.left, c.left, d.left),
    right: wrist(a.right, b.right, c.right, d.right),
    tilt: _curve(a.tilt, b.tilt, c.tilt, d.tilt, x),
    dip: _curve(a.dip, b.dip, c.dip, d.dip, x),
  );
}

class GestureActor extends StatefulWidget {
  const GestureActor({
    super.key,
    required this.action,
    required this.face,
    required this.cueId,
    required this.reduced,
    this.resting = false,
  });
  final StageAction action;
  final String cueId;
  final Widget face;
  final bool reduced;
  final bool resting;
  @override
  State<GestureActor> createState() => _ActorState();
}

class _ActorState extends State<GestureActor>
    with SingleTickerProviderStateMixin {
  late final AnimationController clock = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2100),
  );
  _Pose start = _rest;
  @override
  void initState() {
    super.initState();
    play();
  }

  void play() {
    if (widget.reduced || (widget.resting && start == _rest)) {
      clock.value = 1;
    } else {
      clock.duration = Duration(milliseconds: widget.resting ? 360 : 2100);
      clock.forward(from: 0);
    }
  }

  @override
  void didUpdateWidget(GestureActor old) {
    super.didUpdateWidget(old);
    if (old.action != widget.action ||
        old.cueId != widget.cueId ||
        old.resting != widget.resting ||
        old.reduced != widget.reduced) {
      start = _sample(old.action, clock.value, start, old.resting);
      play();
    }
  }

  @override
  void dispose() {
    clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: SizedBox(
      width: 136,
      height: 128,
      child: AnimatedBuilder(
        animation: clock,
        child: widget.face,
        builder: (_, face) {
          final p = _sample(widget.action, clock.value, start, widget.resting);
          return CustomPaint(
            painter: _Body(p, widget.action, widget.resting ? 1 : clock.value),
            foregroundPainter: _Hands(p),
            child: Stack(
              children: [
                Positioned(
                  left: 35 + p.tilt * 22,
                  top: 7 + p.dip * .72,
                  width: 66,
                  height: 66,
                  child: Transform.rotate(angle: p.tilt * .64, child: face),
                ),
              ],
            ),
          );
        },
      ),
    ),
  );
}

Offset _collar(_Pose pose) => Offset(68 + pose.tilt * 12, 71 + pose.dip * .55);

// The portrait is opaque. Paint the hands above its rim so the chin and
// cheek cannot hide a raised hand. Keep the sleeves behind the portrait.
class _Hands extends CustomPainter {
  const _Hands(this.pose);
  final _Pose pose;

  @override
  bool shouldRepaint(_Hands old) => old.pose != pose;

  @override
  void paint(Canvas canvas, Size size) {
    final origin = _collar(pose);
    final brush = Paint()..color = const Color(0xffffc99f);
    void hand(Offset wrist, double side) {
      final center = origin + wrist;
      canvas.drawCircle(center, 6.5, brush);
      // A thumb stays on its own hand even when the wrists cross.
      canvas.drawCircle(center + Offset(-5 * side, -3), 3, brush);
    }

    hand(pose.left, -1);
    hand(pose.right, 1);
  }
}

class _Body extends CustomPainter {
  const _Body(this.pose, this.action, this.time);
  final _Pose pose;
  final StageAction action;
  final double time;
  @override
  bool shouldRepaint(_Body old) =>
      old.pose != pose || old.action != action || old.time != time;
  @override
  void paint(Canvas canvas, Size size) {
    final origin = _collar(pose);
    canvas.translate(origin.dx, origin.dy);
    final brush = Paint()..strokeCap = StrokeCap.round;
    const ink = Color(0xff213954),
        shirt = Color(0xff258681),
        gold = Color(0xffffbc49);
    void line(Offset a, Offset b, double width, Color c) => canvas.drawLine(
      a,
      b,
      brush
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..color = c,
    );
    void dot(Offset a, double radius, Color c) => canvas.drawCircle(
      a,
      radius,
      brush
        ..style = PaintingStyle.fill
        ..color = c,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-23, -7, 46, 53),
        const Radius.circular(17),
      ),
      brush..color = shirt,
    );
    line(const Offset(-11, 0), const Offset(0, 10), 4, Colors.white);
    line(const Offset(11, 0), const Offset(0, 10), 4, Colors.white);
    dot(const Offset(0, 20), 2, gold);
    for (final side in [-1.0, 1.0]) {
      final shoulder = Offset(side * 17, 5);
      final wrist = side < 0 ? pose.left : pose.right;
      final delta = wrist - shoulder;
      final mid = Offset.lerp(shoulder, wrist, .5)!;
      // As the wrist moves inward, keep the elbow below the chin. Shorten
      // the projected bend so neither arm segment stretches past 26 units.
      final axis =
          Offset(-side * delta.dy, delta.dx.abs()) /
          math.sqrt(delta.distanceSquared + 64);
      final projection = (delta.dx * axis.dx + delta.dy * axis.dy).abs() / 2;
      final reach = math.max(0.0, 26 * 26 - delta.distanceSquared / 4);
      final bend = math.sqrt(reach + projection * projection) - projection;
      final elbow = mid + axis * bend;
      line(shoulder, elbow, 14, shirt);
      line(elbow, wrist, 12, shirt);
      line(Offset.lerp(elbow, wrist, .76)!, wrist, 12, gold);
    }
    if (time > .12 && time < .91) {
      final center = Offset.lerp(pose.left, pose.right, .5)!;
      switch (action) {
        case StageAction.photo:
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(center: center, width: 34, height: 22),
              const Radius.circular(5),
            ),
            brush
              ..style = PaintingStyle.fill
              ..color = ink,
          );
          dot(center, 8, Colors.white);
          dot(center, 5, shirt);
          if (time > .57 && time < .66)
            dot(center + const Offset(12, -11), 5, gold);
        case StageAction.wash:
          for (int i = 0; i < 5; i++) {
            final t = (time * 2.5 + i * .21) % 1;
            canvas.drawCircle(
              center + Offset((i - 2) * 6.0, -t * 19),
              2 + t * 2,
              brush
                ..style = PaintingStyle.stroke
                ..strokeWidth = 1.4
                ..color = Colors.white,
            );
          }
        case StageAction.eat:
          line(
            pose.left + const Offset(-6, -3),
            pose.left + const Offset(15, -3),
            6,
            Colors.white,
          );
          dot(pose.right + const Offset(-5, -4), 5, gold);
        case StageAction.drink:
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(
                center: pose.right + const Offset(-5, -5),
                width: 15,
                height: 19,
              ),
              const Radius.circular(4),
            ),
            brush
              ..style = PaintingStyle.fill
              ..color = gold,
          );
        case StageAction.drive:
          canvas.drawCircle(
            center,
            19,
            brush
              ..style = PaintingStyle.stroke
              ..color = ink
              ..strokeWidth = 4,
          );
          line(pose.left, pose.right, 4, ink);
          dot(center, 6, ink);
        case StageAction.read:
          for (final s in [-1.0, 1.0]) {
            final edge = center + Offset(s * 21, -5);
            final page = Path()
              ..moveTo(center.dx, center.dy + 12)
              ..lineTo(edge.dx, edge.dy + 12)
              ..lineTo(edge.dx, edge.dy - 11)
              ..lineTo(center.dx, center.dy - 11)
              ..close();
            canvas.drawPath(
              page,
              brush
                ..style = PaintingStyle.fill
                ..color = s < 0 ? Colors.white : const Color(0xffcce7fe),
            );
          }
        case StageAction.lift:
          final item = time < .2 ? _scores[action]!.first.right : pose.right;
          line(
            item + const Offset(-6, 8),
            item + const Offset(10, -14),
            5,
            gold,
          );
        case StageAction.cheer:
          for (final s in [-1.0, 1.0]) {
            dot(Offset(56 * s, -32), 3, gold);
            dot(Offset(49 * s, -43), 2, shirt);
          }
        default:
          break;
      }
    }
  }
}

/// The actor has no dependency on lesson IDs, translations or a phrase list.
class SpeechActor extends StatefulWidget {
  const SpeechActor({
    super.key,
    required this.speech,
    required this.motion,
    required this.face,
  });
  final MiaSpeech speech;
  final CoachMotion motion;
  final Widget face;
  @override
  State<SpeechActor> createState() => _SpeechActorState();
}

class _SpeechActorState extends State<SpeechActor>
    with SingleTickerProviderStateMixin {
  late final ticker = createTicker(_tick);
  int turn = -1;
  Duration? last;
  Duration? pauseStart;
  StageAction? action;
  int serial = 0;
  bool speaking = false;
  void _tick(Duration elapsed) {
    final speech = widget.speech;
    final bool fresh = turn != speech.turn;
    if (fresh) {
      turn = speech.turn;
      last = null;
    }
    final next = speech.currentAction;
    final bool voiced = speech.articulating;
    // Let the lips close on a brief consonant without restarting both arms.
    // A real interruption or a new turn always takes effect immediately.
    if (!fresh && speaking && speech.active && !voiced) {
      pauseStart ??= elapsed;
      if (elapsed - pauseStart! < const Duration(milliseconds: 110)) return;
    } else {
      pauseStart = null;
    }
    if (!fresh && action == next && speaking == voiced) return;
    if (!fresh &&
        voiced &&
        last != null &&
        elapsed - last! < const Duration(milliseconds: 850))
      return;
    if (next != null) {
      last = elapsed;
    } else if (!voiced) {
      last = null;
    }
    setState(() {
      speaking = voiced;
      action = next;
      serial++;
    });
  }

  @override
  void initState() {
    super.initState();
    ticker.start();
  }

  @override
  void dispose() {
    ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final selected = switch (widget.motion) {
      CoachMotion.celebrating => StageAction.cheer,
      CoachMotion.encouraging => StageAction.support,
      CoachMotion.listening => StageAction.listen,
      CoachMotion.thinking => StageAction.think,
      _ => action ?? StageAction.explain,
    };
    return FittedBox(
      fit: BoxFit.contain,
      child: GestureActor(
        action: selected,
        face: ClipOval(child: widget.face),
        cueId: '$serial-${widget.motion.name}',
        resting:
            !speaking &&
            (widget.motion == CoachMotion.idle ||
                (widget.motion == CoachMotion.speaking &&
                    widget.speech.started)),
        reduced: MediaQuery.disableAnimationsOf(context),
      ),
    );
  }
}
