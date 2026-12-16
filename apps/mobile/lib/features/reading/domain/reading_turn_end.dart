import 'dart:math' as math;

/// A single, explicitly started listening turn. Times are elapsed since the
/// microphone opened. A stalled meter must never turn a dropout into a send.
class ReadingTurnEnd {
  int _lastSample = 0;
  int _lastVoice = 0;
  int _firstVoice = 0;
  int _hits = 0;
  final List<double> _baseline = <double>[];
  double _peak = -90;
  bool _finished = false;

  bool get heardSpeech => _hits >= 2;

  bool add(double db, int elapsedMs) {
    if (_finished || db.isNaN || elapsedMs <= _lastSample) return false;
    if (elapsedMs - _lastSample > 320) {
      _lastVoice = elapsedMs;
      if (!heardSpeech) _hits = 0;
    }
    _lastSample = elapsedMs;
    final double level = db.clamp(-90.0, 0.0);
    _peak = math.max(_peak, level);
    if (_baseline.length == 30) _baseline.removeAt(0);
    _baseline.add(level);
    final List<double> sorted = [..._baseline]..sort();
    // Combine recent background and peak. A continuous fan should not
    // hold the microphone open after a louder word.
    final double floor = sorted[sorted.length ~/ 5];
    final double trigger = sorted.length < 4
        ? -43
        : math.min(floor + 10, _peak - 8).clamp(-46.0, -20.0);
    if (level >= trigger - (heardSpeech ? 3 : 0)) {
      if (!heardSpeech && elapsedMs - _lastVoice > 240) _hits = 0;
      if (_hits++ == 0) _firstVoice = elapsedMs;
      _lastVoice = elapsedMs;
      return false;
    }
    if (!heardSpeech) return false;
    // Leave extra thinking time inside a sentence.
    final int pause = _lastVoice - _firstVoice < 650 ? 1120 : 1440;
    _finished = elapsedMs - _lastVoice >= pause;
    return _finished;
  }
}
