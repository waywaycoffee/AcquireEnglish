import 'dart:convert';
import 'semantic_motion.dart';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

String _inflate(Uint8List bytes) => utf8.decode(gzip.decode(bytes));

// Keep the dictionary as one string, indexed by two-letter prefix.
class MiaDictionary {
  MiaDictionary(this.text) {
    int start = 0;
    while (start < text.length) {
      final end = text.indexOf('\n', start);
      if (end < 0) break;
      if (end - start >= 2)
        offsets.putIfAbsent(text.substring(start, start + 2), () => start);
      start = end + 1;
    }
  }
  final String text;
  final offsets = <String, int>{};
  static MiaDictionary? shared;
  static Future<void>? _pending;
  static Future<void> warm() => _pending ??= _read();
  static Future<void> _read() async {
    try {
      final data = await rootBundle.load('assets/data/phoneme/cmudict.dict.gz');
      shared = await compute(_decode, Uint8List.sublistView(data));
    } catch (_) {
      _pending = null;
    }
  }

  static MiaDictionary _decode(Uint8List bytes) =>
      MiaDictionary(_inflate(bytes));

  Iterable<String> phones(String word) {
    final key = '$word ';
    int? at = offsets[key.substring(0, 2)];
    if (at != null) {
      for (int i = at; i >= 0 && text.startsWith(key.substring(0, 2), i);) {
        final end = text.indexOf('\n', i);
        if (text.startsWith(key, i)) {
          return text
              .substring(i + key.length, end < 0 ? null : end)
              .split('#')
              .first
              .trim()
              .split(' ');
        }
        if (end < 0) break;
        i = end + 1;
      }
    }
    return spelling(word);
  }

  static Iterable<String> spelling(String word) =>
      RegExp('th|ch|sh|ph|oo|ee|ow|[a-z]')
          .allMatches(word)
          .map(
            (m) => switch (m[0]) {
              'ph' => 'F',
              'oo' => 'UW',
              'ee' => 'IY',
              'a' => 'AE',
              'o' => 'OW',
              'i' => 'IH',
              'e' => 'EH',
              'u' => 'UH',
              _ => m[0]!.toUpperCase(),
            },
          );
}

String miaShape(String phone) =>
    switch (phone.replaceAll(RegExp('[012]'), '').toLowerCase()) {
      'p' || 'b' || 'm' || 'pause' => 'closed',
      'th' ||
      'dh' ||
      'f' ||
      'v' ||
      'l' ||
      'r' ||
      'w' ||
      'ae' => phone.replaceAll(RegExp('[012]'), '').toLowerCase(),
      'ch' || 'jh' => 'ch',
      'sh' || 'zh' => 'sh',
      'iy' || 'ih' || 'ey' => 'i',
      'uw' || 'uh' || 'ow' || 'oy' || 'ao' => 'u',
      'aa' || 'ay' || 'aw' => 'wide',
      _ => 'half',
    };

typedef MiaPose = ({String a, String b, double mix});

// Native reports the energy of the window at the playback head, not the
// network receive time. Evaluate between callbacks on the portrait's clock.
class _LiveMouth {
  double _at = 0;
  double _lastVoice = 0;
  double _from = 0;
  double _target = 0;

  bool active(double ms) => ms - _lastVoice < 180;
  bool articulating(double ms) => _target > 0 && ms - _at < 55;

  double _opening(double ms) {
    if (!active(ms)) return 0;
    final double elapsed = ms - _at;
    // Follow the last sample for up to two missed 20 ms callbacks, then
    // release even if the device never sends its final silent window.
    final double held = math.min(55, elapsed);
    final double tau = _target > _from ? 23 : 34;
    final double value = _target + (_from - _target) * math.exp(-held / tau);
    return elapsed > held ? value * math.exp((held - elapsed) / 25) : value;
  }

  void update(double ms, double level) {
    _from = _opening(ms);
    _at = ms;
    _target = level <= .01 ? 0 : .79 * math.sqrt((level - .01) / .99);
    if (_target > 0) _lastVoice = ms;
  }

  MiaPose pose(double ms) {
    final double open = _opening(ms);
    if (open < .012) return MiaSpeech.rest;
    // The shader's half-open jaw is at .44. Energy alone cannot tell
    // vowels or consonants apart, so only blend adjacent aperture frames.
    const double half = .44;
    return open < half
        ? (a: 'closed', b: 'half', mix: open / half)
        : (a: 'half', b: 'wide', mix: (open - half) / (1 - half));
  }
}

class MiaSpeech {
  MiaSpeech({this.phoneCall = false}) : _clock = Stopwatch();

  @visibleForTesting
  MiaSpeech.withClock(this._clock, {this.phoneCall = false});

  // Stable through silence, interruption and redial, independently of _live.
  final bool phoneCall;

  static const rest = (a: 'closed', b: 'closed', mix: 0.0);
  final Stopwatch _clock;
  _LiveMouth? _live;
  double get _liveMs => _clock.elapsedMicroseconds / 1000;
  final _beats = <({int start, int offset, String shape})>[];
  final _punctuation = <int>{};
  int _total = 0, _duration = 0, _anchor = 0;
  bool question = false, praise = false;
  List<double> _strength = const [];
  int _drift = 0;
  List<int> _voiced = const [];

  /// Playback RMS scaled by the native player (PCM16 RMS / 6500, 0..1).
  /// Feed silence for natural pauses. Stop on interruption or mode change.
  void liveLevel(double level) {
    // Late playback callbacks must not displace a prepared TTS timeline.
    if (_beats.isNotEmpty) return;
    final double value = level.isFinite ? level.clamp(0.0, 1.0) : 0;
    if (_live == null) {
      if (value <= .01) return;
      turn++;
      question = praise = false;
      _clock
        ..reset()
        ..start();
      _live = _LiveMouth();
    }
    _live!.update(_liveMs, value);
  }

  // 20 ms PCM windows. Ignore RIFF metadata and measure actual pauses,
  // retaining the dictionary order for articulation inside voiced spans.
  void waveform(Uint8List bytes) {
    if (_strength.isNotEmpty || _beats.isEmpty) return;
    final data = ByteData.sublistView(bytes);
    if (bytes.length < 44 ||
        data.getUint32(0) != 0x52494646 ||
        data.getUint32(8) != 0x57415645)
      return;
    int stride = 0;
    for (int p = 12; p + 8 <= bytes.length;) {
      final tag = data.getUint32(p);
      final len = data.getUint32(p + 4, Endian.little);
      p += 8;
      if (tag == 0x666d7420 && len >= 16 && p + 16 <= bytes.length) {
        if (data.getUint16(p, Endian.little) != 1 ||
            data.getUint16(p + 14, Endian.little) != 16)
          return;
        stride = data.getUint32(p + 8, Endian.little) ~/ 50;
        stride -= stride % 2;
      }
      if (tag == 0x64617461 && stride >= 2) {
        final end = (p + len).clamp(0, bytes.length);
        final power = <double>[];
        for (int i = p; i + stride <= end; i += stride) {
          double sum = 0;
          for (int j = i; j < i + stride; j += 2) {
            final v = data.getInt16(j, Endian.little) / 32768;
            sum += v * v;
          }
          power.add(2 * sum / stride);
        }
        _applyPower(power);
        return;
      }
      p += len + (len % 2);
    }
  }

  /// Server-provided linear RMS in 20 ms windows, quantized to one byte.
  /// Accept a single timing source per utterance, whichever arrives first.
  void envelope(Uint8List rms) {
    if (_strength.isNotEmpty ||
        _beats.isEmpty ||
        rms.isEmpty ||
        rms.length > 3000) {
      return;
    }
    _applyPower(
      List<double>.generate(rms.length, (int i) {
        final double level = rms[i] / 255;
        return level * level;
      }, growable: false),
    );
  }

  void _applyPower(List<double> power) {
    if (power.isEmpty) return;
    final sorted = [...power]..sort();
    final peak = math.max(sorted[sorted.length * 95 ~/ 100], .000008);
    final threshold = (peak * .002).clamp(.000008, .00025);
    final voiced = <int>[0];
    for (int i = 0; i < power.length; i++) {
      final isVoice =
          power[i] > threshold ||
          (i > 0 && power[i - 1] > threshold) ||
          (i + 1 < power.length && power[i + 1] > threshold);
      voiced.add(voiced.last + (isVoice ? 1 : 0));
    }
    // Average three windows before mapping RMS to aperture. Keep soft
    // vowels readable and preserve closed consonants irrespective of level.
    _strength = List.generate(power.length, (i) {
      final before = power[math.max(0, i - 1)];
      final after = power[math.min(power.length - 1, i + 1)];
      final rms = math.sqrt((before + 2 * power[i] + after) / (4 * peak));
      return .60 + .40 * math.min(1.0, rms * 2);
    }, growable: false);
    _voiced = voiced;
    _duration = power.length * 20;
    if (voiced.last > 0) _alignPhrases();
  }

  // Pauses already occupy time in the WAV. Keep only articulation on the
  // voiced clock and anchor phrase starts to nearby observed silence.
  void _alignPhrases() {
    if (_beats.length < 2 || _total <= 0) return;
    final boundaries = <int>{};
    var elapsed = 0;
    final original = _beats.toList();
    _beats.clear();
    for (var i = 0; i < original.length - 1; i++) {
      if (_punctuation.contains(i)) {
        if (elapsed > 0) boundaries.add(elapsed);
        continue;
      }
      final beat = original[i];
      _beats.add((start: elapsed, offset: beat.offset, shape: beat.shape));
      elapsed += original[i + 1].start - beat.start;
    }
    _punctuation.clear();
    if (_beats.isEmpty) return;
    final gaps = <int>[];
    for (var i = 1; i < _voiced.length; i++) {
      final start = i - 1;
      while (i < _voiced.length && _voiced[i] == _voiced[start]) {
        i++;
      }
      if (i - start > 5 && _voiced[start] > 0 && i < _voiced.length) {
        gaps.add(_voiced[start]);
      }
    }
    final anchors = <int, int>{0: 0};
    for (final boundary in boundaries) {
      if (boundary == elapsed) continue;
      final estimate = boundary * _voiced.last / elapsed;
      double distance = (_voiced.last * .18).clamp(2.0, 24.0);
      final last = anchors.values.last;
      for (final gap in gaps) {
        final delta = (estimate - gap).abs();
        if (gap > last && delta < distance) {
          anchors[boundary] = gap;
          distance = delta;
        }
      }
    }
    anchors[elapsed] = _voiced.last;
    final marks = anchors.keys.toList();
    var segment = 0;
    for (var i = 0; i < _beats.length; i++) {
      final beat = _beats[i];
      while (beat.start >= marks[segment + 1]) {
        segment++;
      }
      final a = marks[segment], b = marks[segment + 1];
      final frame =
          anchors[a]! +
          (beat.start - a) * (anchors[b]! - anchors[a]!) / (b - a);
      _beats[i] = (
        start: (frame * 20).round(),
        offset: beat.offset,
        shape: beat.shape,
      );
    }
    _total = _voiced.last * 20;
  }

  // Pay off small media callback discrepancies gradually. Even an early
  // callback cannot turn the clock backwards during this 140 ms correction.
  double get _playhead {
    final elapsed = _clock.elapsedMilliseconds;
    return _anchor + elapsed + _drift * (1 - elapsed / 140).clamp(0.0, 1.0);
  }

  /// A media position, word callback or audible live window has arrived.
  bool get started => _clock.isRunning;
  bool get active =>
      _live?.active(_liveMs) ?? (_clock.isRunning && _playhead < _duration);
  int turn = 0;
  List<MotionCue> _actions = const [];
  StageAction? get currentAction =>
      _live == null && active ? actionAt(_playhead / _duration) : null;

  bool get articulating {
    if (_live != null) return _live!.articulating(_liveMs);
    if (!active) return false;
    return _voiced.isEmpty || _audibleAt(_playhead / _duration);
  }

  bool _audibleAt(double fraction) {
    if (fraction < 0 || fraction >= 1) return false;
    final int frame = (fraction * (_voiced.length - 1)).floor();
    return _voiced[frame + 1] > _voiced[frame];
  }

  StageAction? actionAt(double fraction) {
    if (_actions.isEmpty || fraction < 0 || fraction >= 1 || _beats.isEmpty)
      return null;
    if (_voiced.isNotEmpty) {
      // The compressed speech clock parks at the *next* word during silence.
      // Do not announce its gesture until playback actually reaches that word.
      if (!_audibleAt(fraction)) return null;
      final double frame = fraction * (_voiced.length - 1);
      fraction =
          (_voiced[frame.floor()] + frame - frame.floor()) / _voiced.last;
    }
    final time = fraction * _total;
    int lo = 0, hi = _beats.length;
    while (lo + 1 < hi) {
      final mid = (lo + hi) ~/ 2;
      if (_beats[mid].start <= time) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    final offset = _beats[lo].offset;
    int a = 0, b = _actions.length;
    while (a < b) {
      final mid = (a + b) ~/ 2;
      if (_actions[mid].offset <= offset) {
        a = mid + 1;
      } else {
        b = mid;
      }
    }
    if (a == 0 || offset - _actions[a - 1].offset > 22) return null;
    return _actions[a - 1].action;
  }

  void stop() {
    turn++;
    _live = null;
    _actions = const [];
    _clock.stop();
    _strength = const [];
    _drift = 0;
    _voiced = const [];
    _beats.clear();
    _punctuation.clear();
    _total = 0;
    _anchor = 0;
  }

  void prepare(String text, {MiaDictionary? dictionary, StageAction? openingGesture}) {
    stop();
    final cues = motionCues(text);
    _actions = openingGesture == null
        ? cues
        : [(offset: 0, action: openingGesture), ...cues.where((cue) => cue.offset >= 6)];
    question = RegExp(r'[?？]$').hasMatch(text.trim());
    praise = RegExp(
      r'\b(nice|great|excellent|well done|good job|perfect)\b|真棒|答对',
      caseSensitive: false,
    ).hasMatch(text);
    final dict = dictionary ?? MiaDictionary.shared;
    void add(String shape, int weight, int offset) {
      _beats.add((start: _total, offset: offset, shape: shape));
      _total += weight;
    }

    for (final m in RegExp(
      r"[a-z]+(?:'[a-z]+)*|[一-龥]|[.,!?，。？！;:]",
    ).allMatches(text.toLowerCase().replaceAll('’', "'"))) {
      final word = m[0]!;
      if (word.codeUnitAt(0) >= 0x4e00 && word.codeUnitAt(0) <= 0x9fa5) {
        add('half', 115, m.start);
        add('closed', 45, m.start);
      } else if (RegExp('[a-z]').hasMatch(word)) {
        for (final p in dict?.phones(word) ?? MiaDictionary.spelling(word)) {
          final shape = miaShape(p);
          final int weight = p.endsWith('1')
              ? 144
              : RegExp('[02]').hasMatch(p)
              ? 100
              : shape == 'closed'
              ? 80
              : 70;
          // Preserve word anchors. A stressed diphthong moves through two
          // mouth targets within its original time slot (e.g. boat, yellow).
          final (String, String)? glide = switch (p) {
            'OW1' || 'OW2' || 'OW0' => ('half', 'u'),
            'AY1' || 'AY2' || 'AY0' => ('wide', 'i'),
            'AW1' || 'AW2' || 'AW0' => ('wide', 'u'),
            'OY1' || 'OY2' || 'OY0' => ('u', 'i'),
            'EY1' || 'EY2' || 'EY0' => ('half', 'i'),
            _ => null,
          };
          if (glide == null) {
            add(shape, weight, m.start);
          } else {
            final int onset = (weight * .56).round();
            add(glide.$1, onset, m.start);
            add(glide.$2, weight - onset, m.start);
          }
        }
      } else {
        _punctuation.add(_beats.length);
        add('closed', word == ',' ? 120 : 205, m.start);
      }
    }
    add('closed', 80, text.length);
    _duration = _total;
  }

  void duration(Duration d) {
    if (d.inMilliseconds > 0) _duration = d.inMilliseconds;
  }

  void position(Duration d) {
    if (d.inMilliseconds <= 0 || _beats.isEmpty) return;
    final delta = _clock.isRunning ? _playhead.round() - d.inMilliseconds : 0;
    _drift = delta.abs() <= 100 && d.inMilliseconds < _duration ? delta : 0;
    _anchor = d.inMilliseconds;
    _clock
      ..reset()
      ..start();
  }

  void word(int start) {
    if (_beats.isEmpty) return;
    final beat = _beats.lastWhere(
      (b) => b.offset <= start,
      orElse: () => _beats.first,
    );
    final first = _beats.firstWhere((b) => b.offset == beat.offset);
    // Convert the compressed voiced offset back to wall time. A word event
    // after a long breath must not rewind the actor into that breath.
    int millis = first.start * _duration ~/ _total;
    if (_voiced.isNotEmpty && _voiced.last > 0) {
      final double target = first.start * _voiced.last / _total;
      final int end = _voiced.indexWhere((v) => v > target);
      if (end > 0) {
        final double frame = end - 1 + target - _voiced[end - 1];
        millis = (frame * _duration / (_voiced.length - 1)).round();
      }
    }
    position(Duration(milliseconds: 1 + millis));
    // A word callback is a discrete pronunciation boundary.
    _drift = 0;
  }

  MiaPose get current =>
      _live?.pose(_liveMs) ?? (active ? sample(_playhead / _duration) : rest);
  MiaPose sample(double fraction) {
    if (_beats.isEmpty || fraction < 0 || fraction >= 1) return rest;
    var strength = 1.0;
    var sincePause = double.infinity;
    var untilPause = double.infinity;
    if (_strength.isNotEmpty) {
      final at = fraction * _strength.length;
      final frame = at.floor().clamp(0, _strength.length - 1);
      if (_voiced[frame] == _voiced[frame + 1]) return rest;
      final next = _strength[math.min(frame + 1, _strength.length - 1)];
      strength = _strength[frame] + (next - _strength[frame]) * (at - frame);
      // The voiced clock skips pauses. Release towards closed on both
      // sides, including gaps without punctuation in the transcript.
      for (int i = frame; i >= frame - 2; i--) {
        if (i == 0 || _voiced[i] == _voiced[i - 1]) {
          sincePause = (at - i) * 20;
          break;
        }
      }
      for (int i = frame + 1; i <= frame + 2; i++) {
        if (i == _strength.length || _voiced[i] == _voiced[i + 1]) {
          untilPause = (i - at) * 20;
          break;
        }
      }
      fraction = (_voiced[frame] + at - frame) / _voiced.last;
    }
    final time = fraction * _total;
    int lo = 0, hi = _beats.length;
    while (lo + 1 < hi) {
      final mid = (lo + hi) ~/ 2;
      if (_beats[mid].start <= time) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    final b = _beats[lo];
    final previous = lo == 0 ? 'closed' : _beats[lo - 1].shape;
    final elapsed = time - b.start;
    final end = lo + 1 < _beats.length ? _beats[lo + 1].start : _total;
    // Short phones should reach their target before the next one starts.
    final blend = ((end - b.start) * .65).clamp(12.0, 48.0);
    final v = (elapsed / blend).clamp(0.0, 1.0);
    final mix = v * v * (3 - 2 * v);
    if (_strength.isEmpty) return (a: previous, b: b.shape, mix: mix);
    final attack = (sincePause / 36).clamp(0.0, 1.0);
    final release = (untilPause / 30).clamp(0.0, 1.0);
    final resumed = sincePause < 48 && elapsed >= sincePause - 1;
    final crossfade = previous != 'closed' && previous != b.shape && !resumed;
    if (crossfade && v < 1) {
      return (a: previous, b: b.shape, mix: mix);
    }
    // Two samplers can either crossfade shapes or scale an open shape
    // towards rest. Ease the amplitude change where the two modes meet.
    final enter = crossfade ? ((elapsed - blend) / 24).clamp(0.0, 1.0) : 1.0;
    final leave = lo + 1 < _beats.length && _beats[lo + 1].shape != b.shape
        ? ((end - time) / 24).clamp(0.0, 1.0)
        : 1.0;
    final aperture = 1 - (1 - strength) * math.min(enter, leave);
    final amount = resumed
        ? attack
        : previous == b.shape
        ? 1.0
        : mix;
    return (a: 'closed', b: b.shape, mix: aperture * amount * release);
  }
}
