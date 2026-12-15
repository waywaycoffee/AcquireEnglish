import 'dart:math' as math;

import 'coach_animation_timeline.dart';

/// One continuous performance per face, independent of viseme rebuilds.
class MiaExpression {
  double attention = 0;
  double smile = .2;
  double brow = .12;
  double nod = 0;
  double blink = 0;
  double gazeX = 0;
  double gazeY = 0;
  double mouthSmile = .22;
  double _last = 0;
  double _nextBlink = 2.41;
  double _lastBlink = -10;
  double _reaction = -10;
  double _nodStrength = 0;
  double _thinkingSince = -10;
  bool _listening = false;
  bool _praising = false;
  bool _thinking = false;
  bool _speaking = false;
  int _blinkIndex = 0;

  // Close quickly and reopen more slowly, with a short full closure.
  static double _ease(double x) {
    final double v = x.clamp(0.0, 1.0);
    return v * v * (3 - 2 * v);
  }

  void update(
    double t,
    CoachMotion motion, {
    required bool active,
    required bool praise,
    required bool question,
  }) {
    final double dt = (t - _last).clamp(0.0, .08);
    _last = t;
    final bool listening = !active && motion == CoachMotion.listening;
    final bool thinking = !active && motion == CoachMotion.thinking;
    if (thinking && !_thinking) _thinkingSince = t;
    final double thinkingTime = t - _thinkingSince;
    // Acknowledge a change of turn once; avoid nodding on a fixed loop.
    if (praise && !_praising || listening && !_listening) {
      _reaction = t + (praise ? .10 : .32);
      _nodStrength = praise ? .65 : .38;
    }
    if (_speaking && !active && t - _lastBlink > 2.1) {
      _nextBlink = math.min(_nextBlink, t + .16);
    }
    if (t >= _nextBlink) {
      _lastBlink = t;
      const List<double> gaps = <double>[
        3.68,
        5.12,
        2.94,
        4.46,
        3.15,
        5.29,
        4.14,
      ];
      _nextBlink = t + gaps[_blinkIndex++ % gaps.length];
    }
    final double elapsed = t - _lastBlink;
    blink = _ease(elapsed / .074) * (1 - _ease((elapsed - .102) / .133));
    _speaking = active;
    _listening = listening;
    _praising = praise;
    _thinking = thinking;

    double follow(double current, double target, double seconds) =>
        target + (current - target) * math.exp(-dt / seconds);
    attention = follow(attention, listening ? .86 : 0, .21);
    smile = follow(
      smile,
      praise
          ? .88
          : listening
          ? .48
          : thinking
          ? .12
          : .2,
      .17,
    );
    brow = follow(
      brow,
      question
          ? .58
          : listening
          ? .36
          : thinking
          ? .28
          : .12,
      .15,
    );
    final double since = t - _reaction;
    final double dip = _ease(since / .18) * (1 - _ease((since - .18) / .31));
    nod = follow(nod, dip * _nodStrength, .06);
    // Relax the smile immediately for speech, then warm up after the sentence.
    mouthSmile = follow(mouthSmile, active ? 0 : smile, active ? .035 : .19);

    // Brief downward glance while considering an answer. Re-establish eye
    // contact well before replying, even when the request takes a long time.
    final double glance = thinking
        ? _ease((thinkingTime - .18) / .11) *
              (1 - _ease((thinkingTime - .88) / .14))
        : 0.0;
    final double drift = listening ? .12 : .36;
    gazeX = follow(gazeX, 2.4 * glance + drift * math.sin(t * 2.37), .055);
    gazeY = follow(
      gazeY,
      1.65 * glance + drift * .45 * math.sin(t * 1.69),
      .055,
    );
  }
}
