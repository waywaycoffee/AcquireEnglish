import 'dart:ui';

import 'mia_body.dart';
import 'mia_gestures.dart';

/// Secondary displacements in the same 1402-unit space as Mia's shoulders.
/// The longer lock crosses the shoulder on the viewer's left.
typedef MiaHairPose = ({Offset left, Offset right, Offset middle, Offset tip});

/// A damped guide strand. Interpolating the moving attachment across small
/// integration steps keeps the response comparable at 30, 60 and 120 Hz.
class _Guide {
  _Guide(this.frequency, this.damping);

  final double frequency;
  final double damping;
  Offset _position = Offset.zero;
  Offset _velocity = Offset.zero;
  Offset _previous = Offset.zero;

  Offset follow(Offset anchor, double elapsed, int steps) {
    if (steps == 0) {
      _velocity = Offset.zero;
      _previous = _position = anchor;
      return anchor;
    }
    final double dt = elapsed / steps;
    final double spring = frequency * frequency * dt;
    final double drag = 1 - 2 * damping * frequency * dt;
    final Offset delta = (anchor - _previous) / steps.toDouble();
    for (int i = 1; i <= steps; i++) {
      final Offset target = _previous + delta * i.toDouble();
      _velocity = _velocity * drag + (target - _position) * spring;
      _position += _velocity * dt;
    }
    _previous = anchor;
    return _position;
  }
}

/// Solve in the camera frame, then remove the motion already supplied by
/// the head and garment. Each segment follows its parent at a lower stiffness.
/// No secondary motion is added while the head and shoulders are still.
class MiaHairRig {
  final _Guide _left = _Guide(24, .72);
  final _Guide _right = _Guide(27, .78);
  final _Guide _middle = _Guide(17, .67);
  final _Guide _tip = _Guide(12, .58);
  double? _time;
  MiaHairPose _pose = (
    left: Offset.zero,
    right: Offset.zero,
    middle: Offset.zero,
    tip: Offset.zero,
  );

  static Offset _limit(Offset p, double x, double y) =>
      Offset(p.dx.clamp(-x, x), p.dy.clamp(-y, y));

  MiaHairPose sample(
    double seconds, {
    required MiaGesture head,
    required double nod,
    required MiaBodyFrame body,
  }) {
    if (seconds == _time) return _pose;
    final double dt = _time == null ? 0 : seconds - _time!;
    _time = seconds;
    // A seek or background pause should never play back the missing swing.
    final int steps = dt <= 0 || dt >= .25
        ? 0
        : (dt * 120).round().clamp(1, 30);
    final Offset spine = Offset(body.shift, -body.lift);
    final Offset left = body.left.shoulder - const Offset(-341, 680);
    final Offset right = body.right.shoulder - const Offset(341, 680);

    // Project the roots about the crown. Roll raises one side and lowers
    // the other. A nod changes both roots without creating a lateral shake.
    final Offset crown =
        spine +
        Offset(20 * head.turn + 116 * head.tilt, 9 * nod + 4 * head.lean);
    final Offset spread = Offset(6 * head.lean, 150 * head.tilt);
    final Offset near = _left.follow(
      (crown - spread) * .83 + left * .17,
      dt,
      steps,
    );
    final Offset far = _right.follow(
      (crown + spread) * .83 + right * .17,
      dt,
      steps,
    );
    // Sliding over the shoulder transmits some, but not all, of its lift.
    final Offset middle = _middle.follow(near * .58 + left * .42, dt, steps);
    final Offset tip = _tip.follow(middle * .82 + spine * .18, dt, steps);
    return _pose = (
      left: _limit(near - spine * .83 - left * .17, 17, 13),
      right: _limit(far - spine * .83 - right * .17, 15, 12),
      middle: _limit(middle - spine * .48 - left * .52, 22, 16),
      tip: _limit(tip - spine * .35 - left * .14, 26, 18),
    );
  }
}
