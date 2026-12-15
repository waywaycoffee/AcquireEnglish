import 'package:common_learn_english/features/digital_human/domain/face_grid_expression.dart';
import 'package:common_learn_english/features/digital_human/domain/mia_gestures.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a sustained reaction settles without replaying on a fixed loop', () {
    final gestures = MiaGestures();
    gestures.sample(0, FaceExpression.praise);
    expect(gestures.sample(.46, FaceExpression.praise).nod, greaterThan(1));
    expect(gestures.sample(5.16, FaceExpression.praise).nod, lessThan(.1));
    expect(gestures.sample(9.86, FaceExpression.praise).nod, lessThan(.1));
    gestures.sample(10, FaceExpression.neutral);
    gestures.sample(11, FaceExpression.praise);
    expect(gestures.sample(11.46, FaceExpression.praise).nod, greaterThan(1));
  });

  test('Mia blends into each reaction and starts a fresh double nod', () {
    final gestures = MiaGestures();
    gestures.sample(0, FaceExpression.think);
    final thinking = gestures.sample(1, FaceExpression.think);
    expect(thinking.turn, lessThan(-.5));
    expect(gestures.sample(1, FaceExpression.expect), thinking);
    final listening = gestures.sample(1.5, FaceExpression.expect);
    expect(listening.lean, greaterThan(.8));
    expect(listening.tilt, greaterThan(.08));
    expect(gestures.sample(1.5, FaceExpression.praise), listening);
    expect(gestures.sample(1.96, FaceExpression.praise).nod, greaterThan(1));
    expect(gestures.sample(2.20, FaceExpression.praise).nod, lessThan(.5));
    expect(gestures.sample(2.44, FaceExpression.praise).nod, greaterThan(.8));
  });
}
