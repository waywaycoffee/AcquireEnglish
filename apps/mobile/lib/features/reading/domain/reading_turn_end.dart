import 'dart:math' as math;

/// A single, explicitly started listening turn. Times are elapsed since the
/// microphone opened. A stalled meter must never turn a dropout into a send.
class ReadingTurnEnd {
  ReadingTurnEnd({this.maximum = limit});
  final Duration maximum;
  static const Duration limit = Duration(seconds: 20);
  static const int _maxSampleGapMs = 320;

  int _lastSample = 0;
  int _lastVoice = 0;
  int _firstVoice = 0;
  int _hits = 0;
  int _hesitations = 0;
  int _resumeHits = 0;
  int _resumeStart = 0;
  int _lastResume = 0;
  final List<double> _baseline = <double>[];
  double _peak = -90;
  bool _finished = false;

  bool get heardSpeech => _hits >= 2;

  bool add(double db, int elapsedMs) {
    if (_finished || db.isNaN || elapsedMs <= _lastSample) return false;
    if (elapsedMs >= maximum.inMilliseconds) {
      _finished = true;
      return false;
    }
    if (elapsedMs - _lastSample > _maxSampleGapMs) {
      _lastVoice = elapsedMs;
      _resumeHits = 0;
      _hesitations = 0;
      if (!heardSpeech) _hits = 0;
    }
    _lastSample = elapsedMs;
    final double level = db.clamp(-90.0, 0.0);
    _peak = math.max(_peak, level);
    if (_baseline.length == 30) _baseline.removeAt(0);
    _baseline.add(level);
    final List<double> sorted = <double>[..._baseline]..sort();
    // Combine recent background and peak. A continuous fan should not
    // hold the microphone open after a louder word.
    final double floor = sorted[sorted.length ~/ 5];
    final double trigger = sorted.length < 4
        ? -43
        : math.min(floor + 10, _peak - 8).clamp(-46.0, -20.0);
    // After roughly half a second of silence require a fresh onset. A tap
    // or two must neither move the end of speech nor earn more thinking time.
    final bool resuming = heardSpeech && elapsedMs - _lastVoice >= 560;
    if (level >= trigger - (heardSpeech && !resuming ? 3 : 0)) {
      if (resuming) {
        if (_resumeHits++ == 0) _resumeStart = elapsedMs;
        if (_resumeHits < 3 || elapsedMs - _resumeStart < 120) return false;
        _resumeHits = 0;
        _lastResume = elapsedMs;
        _hesitations++;
      } else if (elapsedMs - _lastResume >= 2000) {
        // A fluent stretch restores normal response time within this turn.
        _hesitations = 0;
      }
      if (!heardSpeech && elapsedMs - _lastVoice > 240) _hits = 0;
      if (_hits++ == 0) _firstVoice = elapsedMs;
      _lastVoice = elapsedMs;
      return false;
    }
    _resumeHits = 0;
    if (!heardSpeech) return false;
    // Total trailing silence, never an accumulating delay. Near the recording
    // limit leave room for one more meter update, without shortening the usual
    // silence check or using the timeout to submit an unfinished answer.
    final int normal = _lastVoice - _firstVoice < 650 ? 1120 : 1440;
    final int pause = _hesitations < 2
        ? normal
        : (maximum.inMilliseconds - _maxSampleGapMs - _lastVoice).clamp(
            normal,
            _hesitations == 2 ? 2240 : 2720,
          );
    if (elapsedMs - _lastVoice < pause) return false;
    _finished = true;
    return true;
  }
}
