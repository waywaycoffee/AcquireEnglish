import 'dart:typed_data';

import 'package:common_learn_english/features/digital_human/domain/mia_speech.dart';
import 'package:flutter_test/flutter_test.dart';

class _PlaybackClock extends Stopwatch {
  int _us = 0;

  void advance(int ms) => _us += ms * 1000;

  @override
  int get elapsedMicroseconds => _us;

  @override
  int get elapsedMilliseconds => _us ~/ 1000;

  @override
  void reset() {
    super.reset();
    _us = 0;
  }
}

// Same apertures as the three energy-driven frames in MiaFace.
double _opening(MiaPose pose) {
  expect(pose.mix, inInclusiveRange(0.0, 1.0));
  return switch ((pose.a, pose.b)) {
    ('closed', 'closed') => 0,
    ('closed', 'half') => .44 * pose.mix,
    ('half', 'wide') => .44 + .56 * pose.mix,
    _ => throw StateError('Unexpected live viseme'),
  };
}

void main() {
  late _PlaybackClock clock;
  late MiaSpeech speech;

  setUp(() {
    clock = _PlaybackClock();
    speech = MiaSpeech.withClock(clock);
  });

  test('quiet and invalid levels do not start a turn', () {
    <double>[-1, 0, .01, double.nan, double.infinity].forEach(speech.liveLevel);
    expect(speech.started, isFalse);
    expect(speech.active, isFalse);
    expect(speech.articulating, isFalse);
    expect(speech.current, MiaSpeech.rest);
  });

  test('aperture follows playback time between samples and across silence', () {
    speech.liveLevel(2);
    expect(speech.started, isTrue);
    expect(speech.active, isTrue);
    expect(speech.articulating, isTrue);
    expect(speech.currentAction, isNull);
    expect(speech.current, MiaSpeech.rest);
    clock.advance(8);
    final double onset = _opening(speech.current);
    expect(onset, inExclusiveRange(0, .44));
    clock.advance(12);
    final double peak = _opening(speech.current);
    expect(peak, greaterThan(.44));
    speech.liveLevel(0);
    expect(_opening(speech.current), closeTo(peak, .00001));
    expect(speech.articulating, isFalse);
    clock.advance(24);
    expect(_opening(speech.current), inExclusiveRange(0, peak));
    clock.advance(100);
    expect(speech.current, MiaSpeech.rest);
    final int turn = speech.turn;
    speech.liveLevel(.24);
    clock.advance(20);
    expect(_opening(speech.current), greaterThan(0));
    expect(speech.turn, turn);
  });

  test('a stalled stream closes and interruption clears immediately', () {
    speech.liveLevel(.45);
    clock.advance(30);
    expect(speech.current, isNot(MiaSpeech.rest));
    clock.advance(160);
    expect(speech.current, MiaSpeech.rest);
    expect(speech.active, isFalse);
    expect(speech.articulating, isFalse);
    speech.liveLevel(1);
    clock.advance(16);
    expect(speech.current, isNot(MiaSpeech.rest));
    speech.stop();
    expect(speech.started, isFalse);
    expect(speech.current, MiaSpeech.rest);
    speech.liveLevel(.3);
    expect(speech.current, MiaSpeech.rest);
  });

  test('render frequency does not change a sustained level', () {
    final _PlaybackClock sparseClock = _PlaybackClock();
    final MiaSpeech sparse = MiaSpeech.withClock(sparseClock);
    for (final double level in <double>[.1, .6, .3, 0, .2, .1]) {
      speech.liveLevel(level);
      sparse.liveLevel(level);
      for (int i = 0; i < 4; i++) {
        clock.advance(5);
        _opening(speech.current);
      }
      sparseClock.advance(20);
      expect(speech.current, sparse.current);
    }
  });

  test('live and prepared speech do not share clocks or gestures', () {
    speech
      ..prepare('Great?')
      ..stop()
      ..liveLevel(.6);
    clock.advance(20);
    expect(speech.praise, isFalse);
    expect(speech.question, isFalse);
    expect(speech.currentAction, isNull);
    speech.prepare(
      'Thirsty?',
      dictionary: MiaDictionary('thirsty TH ER1 S T IY0\n'),
    );
    expect(speech.started, isFalse);
    speech
      ..envelope(Uint8List.fromList(List<int>.filled(50, 52)))
      ..position(const Duration(milliseconds: 54));
    final MiaPose prepared = speech.current;
    expect(prepared.b, 'th');
    speech.liveLevel(1);
    expect(speech.current, prepared);
    expect(speech.question, isTrue);
  });
}
