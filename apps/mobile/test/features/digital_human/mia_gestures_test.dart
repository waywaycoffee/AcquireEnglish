import 'package:common_learn_english/features/digital_human/domain/face_grid_expression.dart';
import 'package:common_learn_english/features/digital_human/domain/mia_gestures.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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
