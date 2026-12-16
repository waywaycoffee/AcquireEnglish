import 'dart:math';
import 'face_grid_expression.dart';

typedef MiaGesture = ({double tilt, double turn, double nod, double lean});

/// Each reaction starts on the intent change, independent of the blink cycle.
class MiaGestures {
  FaceExpression? _intent;
  double _start = 0;
  MiaGesture _previous = (tilt: 0, turn: 0, nod: 0, lean: 0);
  late MiaGesture _current = _previous;

  MiaGesture sample(
    double seconds,
    FaceExpression intent, {
    bool phoneCall = false,
    double motionScale = 1,
  }) {
    if (_intent != intent || seconds < _start) {
      _previous = _current;
      _start = seconds;
      _intent = intent;
    }
    final double elapsed = seconds - _start;
    // A reaction happens once. A long listening pause should not replay
    // the same double nod, shrug or head shake every few seconds.
    final double beat = elapsed;
    double pulse(double center, double width) {
      final double x = (beat - center) / width;
      return exp(-x * x);
    }

    final double first = pulse(.46, .20);
    final double second = pulse(.94, .19);
    final double accent = pulse(2.8, .30);
    final double energy = .2 + .8 * exp(-max(0, elapsed - 1.8) / 1.65);
    final double sway = sin(elapsed * 1.7) * energy;
    // Tilt is in radians. Turn, nod and forward lean are normalized.
    final (
      double tilt,
      double turn,
      double nod,
      double lean,
    ) = switch (intent) {
      FaceExpression.praise => (
        -.065 * sway,
        .35 * sway,
        1.12 * first + .84 * second + .5 * accent,
        .85,
      ),
      FaceExpression.expect => (
        .086 + .026 * sway,
        .52 + .22 * sway,
        -.38 * first + .82 * second + .68 * accent,
        .95,
      ),
      FaceExpression.think => (
        -.078 + .03 * sway,
        -.84 + .22 * sway,
        -.53 + .42 * accent,
        -.18,
      ),
      FaceExpression.empathy => (
        .074 - .028 * sway,
        -.42 * sway,
        .98 * pulse(.68, .34) + .68 * accent,
        .68,
      ),
      FaceExpression.correct => (
        -.04,
        .8 * sin(elapsed * 7) * pulse(.63, .45),
        .65 * accent,
        .44,
      ),
      FaceExpression.aha => (
        -.08 * sway,
        .64 * sway,
        -.83 * first + .91 * second,
        .92 * first,
      ),
      FaceExpression.demo => (
        .062 * sway,
        .82 * sin(1.9 * elapsed) * energy,
        .75 * first + .44 * second + .91 * accent,
        .45 + .3 * sway,
      ),
      FaceExpression.neutral => (.033 * sway, .4 * sway, .45 * accent, .12),
    };
    // Keep the head steady enough for eye contact on a large portrait.
    // Slow shifts of weight carry across changes of speaking/listening state.
    final double gain =
        motionScale.clamp(0.0, 1.0) *
        (phoneCall
            ? .32 + .11 * sin(.82 * _start) + .065 * sin(1.31 * _start)
            : 1.0);
    final double x = min(1, elapsed / (phoneCall ? .48 : .29));
    final double weight = x * x * (3 - 2 * x);
    double mix(double from, double to) => from + (to * gain - from) * weight;
    return _current = (
      tilt: mix(_previous.tilt, tilt),
      turn: mix(_previous.turn, turn),
      nod: mix(_previous.nod, nod),
      lean: mix(_previous.lean, lean),
    );
  }
}
