import 'dart:math' as math;

import 'coach_animation_timeline.dart';
import 'semantic_motion.dart';

/// Phase drives the action itself (such as wrist rotation during a wave).
/// Weight drives how far the arms reach from rest. A new serial lets the rig
/// start a different movement from the pose actually shown on the last frame.
typedef MiaBodyBeat = ({
  StageAction? action,
  int serial,
  double phase,
  double weight,
  double side,
});

/// One per live portrait. Semantic cues come from the current playback word,
/// while the pose envelope uses monotonic seconds, also during a silent reply.
class MiaBodyCues {
  int _serial = 0;
  int? _turn;
  double _last = 0;
  double? _lastVoice;
  double? _release;
  StageAction? _reaction;
  StageAction? _consumed;
  StageAction? _action;
  double _onset = 0;
  double _length = 1;
  double _intensity = 1;
  double _side = 1;
  double _explainSide = -1;
  bool _generic = false;

  static double _smooth(double x) {
    final double t = x.clamp(0.0, 1.0);
    return t * t * (3 - 2 * t);
  }

  void _start(double now, StageAction action, {bool generic = false}) {
    _action = action;
    _onset = now;
    _release = null;
    _generic = generic;
    _serial++;
    _length = switch (action) {
      StageAction.welcome => 1.85,
      StageAction.listen || StageAction.think => 2.12,
      StageAction.cheer || StageAction.support => 1.48,
      StageAction.explain => 1.36,
      _ => 1.72,
    };
    _intensity = generic ? .74 : 1;
    if (action == StageAction.explain) _explainSide = -_explainSide;
    _side = action == StageAction.explain ? _explainSide : 1;
  }

  MiaBodyBeat sample(
    double seconds, {
    required int turn,
    required CoachMotion motion,
    required bool active,
    required bool voiced,
    required bool question,
    required bool praise,
    required StageAction? semantic,
  }) {
    if (seconds < _last) {
      // The ticker may restart when the portrait returns to the foreground.
      _turn = null;
      _reaction = null;
      _action = null;
    }
    _last = seconds;
    final bool changed = turn != _turn;
    if (changed) {
      _turn = turn;
      _consumed = null;
      _lastVoice = null;
    }
    final StageAction? reaction = switch (motion) {
      CoachMotion.listening => StageAction.listen,
      CoachMotion.thinking => StageAction.think,
      CoachMotion.celebrating => StageAction.cheer,
      CoachMotion.encouraging => StageAction.support,
      _ => null,
    };
    final bool wasReacting = _reaction != null;
    if (reaction != null) {
      // A long wait for an answer should never loop an ear or chin gesture.
      if (reaction != _reaction) _start(seconds, reaction);
      _lastVoice = null;
      _consumed = null;
    } else if (active && voiced) {
      final bool first = _lastVoice == null;
      _lastVoice = seconds;
      // Let an explicit word take over an introductory hand beat, but give
      // denser phrases time to land before choosing the current word again.
      final StageAction? cue =
          semantic ??
          (first && praise
              ? StageAction.cheer
              : first && question
              ? StageAction.open
              : null);
      final double age = seconds - _onset;
      if (cue != null &&
          cue != _consumed &&
          (first || _action == null || age >= (_generic ? .46 : 1.14))) {
        _start(seconds, cue);
        _consumed = cue;
      } else if (first || (_action == null && age >= _length + 1.18)) {
        // No word cue in this stretch. Alternate the leading hand and leave
        // a full pause between accents rather than bouncing on every syllable.
        _start(seconds, StageAction.explain, generic: true);
      }
    } else if (_action != null) {
      // Bridge unvoiced consonants, but lower the hands on a genuine pause.
      // Allow short praise to register unless the turn was explicitly stopped.
      // A live stream without a media clock also reports inactive for
      // each closed mouth. Only a real stop or a sustained gap ends it.
      final bool stopped = !active && motion != CoachMotion.speaking;
      if (changed ||
          wasReacting ||
          stopped ||
          seconds - (_lastVoice ?? 0) >= .24) {
        final bool finishPraise =
            !changed && !wasReacting && _action == StageAction.cheer;
        if (changed && _release != null && _release! > seconds) {
          _release = seconds;
        }
        _release ??= finishPraise ? math.max(_onset + .54, seconds) : seconds;
        if (stopped) _lastVoice = null;
      }
    }
    _reaction = reaction;

    // An interrupted reach should not keep rising while it fades out.
    final double sampleTime = math.min(seconds, _release ?? seconds);
    final double phase = ((sampleTime - _onset) / _length).clamp(0.0, 1.0);
    final double release = _release == null
        ? 1
        : 1 - _smooth((seconds - _release!) / .34);
    if (phase >= 1 || release <= 0) _action = null;
    return (
      action: _action,
      serial: _serial,
      phase: _action == null ? 1 : phase,
      weight: _action == null
          ? 0
          : _intensity *
                _smooth(phase / .24) *
                _smooth((1 - phase) / .31) *
                release,
      side: _side,
    );
  }
}
