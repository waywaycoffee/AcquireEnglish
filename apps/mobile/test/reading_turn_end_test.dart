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
