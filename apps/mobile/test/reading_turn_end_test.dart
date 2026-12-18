import 'package:common_learn_english/features/reading/domain/reading_turn_end.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late ReadingTurnEnd gate;
  late int ms;
  setUp(() {
    gate = ReadingTurnEnd();
    ms = 0;
  });

  int feed(double db, int count) {
    int sends = 0;
    for (int i = 0; i < count; i++) {
      if (gate.add(db, ms += 80)) sends++;
    }
    return sends;
  }

  test(
    'manual mic still sends once after a long thinking pause beyond 20 seconds',
    () {
      gate = ReadingTurnEnd(maximum: const Duration(seconds: 55));
      expect(feed(-70, 270), 0);
      expect(feed(-24, 13), 0);
      expect(feed(-68, 10), 0);
      expect(feed(-24, 8), 0);
      expect(feed(-68, 50), 1);
    },
  );

  void haltingAnswer() {
    expect(feed(-64, 8), 0);
    expect(feed(-24, 5), 0);
    for (int i = 0; i < 2; i++) {
      expect(feed(-64, 9), 0);
      expect(feed(-30, 5), 0);
    }
  }

  test('silence and isolated taps never submit a turn', () {
    for (int i = 0; i < 5; i++) {
      expect(feed(-70, 13), 0);
      expect(feed(-8, 1), 0);
    }
    expect(feed(-80, 32), 0);
    expect(gate.heardSpeech, isFalse);
  });

  test('one short answer ends just once and allows a thinking pause', () {
    expect(feed(-60, 40), 0);
    expect(feed(-25, 4), 0);
    expect(gate.heardSpeech, isTrue);
    expect(feed(-62, 13), 0);
    expect(feed(-62, 1), 1);
    expect(feed(-62, 20), 0);
  });

  test('a hesitation within a longer answer does not cut off the end', () {
    expect(feed(-63, 6), 0);
    expect(feed(-19, 18), 0);
    expect(feed(-60, 15), 0);
    expect(feed(-34, 6), 0);
    expect(feed(-65, 17), 0);
    expect(feed(-65, 1), 1);
  });

  test('two clear restarts allow 2240 ms of thinking time, once', () {
    haltingAnswer();
    expect(feed(-64, 27), 0);
    expect(feed(-64, 1), 1);
    expect(feed(-64, 40), 0);
  });

  test('the child can continue after 2 s, with silence capped at 2720 ms', () {
    haltingAnswer();
    for (int i = 0; i < 3; i++) {
      expect(feed(-64, 25), 0);
      expect(feed(-31, 5), 0);
    }
    expect(feed(-64, 33), 0);
    expect(feed(-64, 1), 1);
  });

  test('normal word gaps and a fluent finish keep the 1440 ms response', () {
    haltingAnswer();
    expect(feed(-27, 32), 0);
    for (int i = 0; i < 3; i++) {
      expect(feed(-64, 4), 0);
      expect(feed(-26, 4), 0);
    }
    expect(feed(-64, 17), 0);
    expect(feed(-64, 1), 1);
  });

  test('brief taps after speech do not restart the silence timer', () {
    expect(feed(-64, 8), 0);
    expect(feed(-21, 12), 0);
    for (int i = 0; i < 2; i++) {
      expect(feed(-64, 6), 0);
      expect(feed(-8, 2), 0);
    }
    expect(feed(-64, 1), 0);
    expect(feed(-64, 1), 1);
  });

  test('meter dropouts cannot count as pauses or trigger a send', () {
    expect(feed(-64, 8), 0);
    expect(feed(-25, 12), 0);
    for (int i = 0; i < 2; i++) {
      ms += 2000;
      expect(feed(-64, 2), 0);
      expect(feed(-31, 5), 0);
    }
    expect(feed(-64, 17), 0);
    expect(feed(-64, 1), 1);
  });

  test('extra thinking time fits within the remaining recording budget', () {
    expect(feed(-25, 183), 0);
    haltingAnswer();
    expect(ms, 17920);
    expect(feed(-64, 21), 0);
    expect(feed(-64, 1), 1);
    expect(ms, 19680);
  });

  test('the hard timeout cannot submit a still unfinished answer', () {
    expect(feed(-22, 240), 0);
    expect(ms, 19200);
    expect(feed(-64, 30), 0);
    expect(gate.add(-64, ms + 80), isFalse);
  });

  test('a louder answer over fan noise can finish', () {
    expect(feed(-35, 15), 0);
    expect(feed(-15, 11), 0);
    expect(feed(-35, 26), 1);
  });

  test('a delayed amplitude update cannot send the answer', () {
    expect(feed(-62, 7), 0);
    expect(feed(-15, 6), 0);
    ms += 3000;
    expect(feed(-60, 5), 0);
    expect(feed(-25, 3), 0);
    expect(feed(-60, 24), 1);
  });
}
