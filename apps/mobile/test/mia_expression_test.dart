import 'package:common_learn_english/features/digital_human/domain/coach_animation_timeline.dart';
import 'package:common_learn_english/features/digital_human/domain/mia_expression.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late MiaExpression face;
  setUp(() => face = MiaExpression());

  void frame(double time, CoachMotion motion, {bool praise = false}) =>
      face.update(
        time,
        motion,
        active: motion == CoachMotion.speaking,
        praise: praise,
        question: false,
      );

  test('blinks close faster than they reopen and vary their intervals', () {
    frame(2.41, CoachMotion.idle);
    frame(2.47, CoachMotion.idle);
    expect(face.blink, greaterThan(.85));
    frame(2.57, CoachMotion.idle);
    expect(face.blink, greaterThan(.5));
    frame(2.65, CoachMotion.idle);
    expect(face.blink, 0);
    face = MiaExpression();
    final List<double> starts = <double>[];
    for (int i = 0; i < 1600; i++) {
      final double prior = face.blink;
      frame(i / 100, CoachMotion.idle);
      if (prior == 0 && face.blink > 0) starts.add(i / 100);
      expect(face.blink, inInclusiveRange(0, 1));
      expect(face.nod, 0);
    }
    expect(starts.length, greaterThanOrEqualTo(3));
    expect(
      ((starts[1] - starts[0]) - (starts[2] - starts[1])).abs(),
      greaterThan(.5),
    );
  });

  test('Mia acknowledges each listening turn once and holds eye contact', () {
    for (int i = 0; i <= 600; i++) {
      frame(i / 100, CoachMotion.listening);
      if (i == 56) expect(face.nod, greaterThan(.25));
      if (i >= 120) {
        expect(face.nod, lessThan(.01));
        expect(face.gazeX.abs(), lessThan(.15));
      }
    }
    expect(face.mouthSmile, closeTo(.48, .01));
    frame(6.01, CoachMotion.speaking);
    expect(face.mouthSmile, inInclusiveRange(.3, .47));
    for (int i = 602; i <= 630; i++) {
      frame(i / 100, CoachMotion.speaking);
    }
    expect(face.mouthSmile, lessThan(.01));
    expect(face.attention, lessThan(.3));
  });

  test(
    'thinking glance resolves before the next turn with no repeated eye dart',
    () {
      for (int i = 0; i < 800; i++) {
        frame(i / 100, CoachMotion.thinking);
        if (i == 55) expect(face.gazeX, greaterThan(2));
        if (i >= 145) expect(face.gazeX.abs(), lessThan(.4));
      }
    },
  );
}
