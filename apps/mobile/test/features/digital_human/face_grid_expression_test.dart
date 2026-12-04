import 'package:flutter_test/flutter_test.dart';

import '../../../lib/features/digital_human/domain/coach_animation_timeline.dart';
import '../../../lib/features/digital_human/domain/face_grid_expression.dart';

void main() {
  test('open/wide map to full mouth level for readable jaw drop', () {
    expect(faceMouthLevel(CoachViseme.closed), 0);
    expect(faceMouthLevel(CoachViseme.rounded), 1);
    expect(faceMouthLevel(CoachViseme.open), 2);
    expect(faceMouthLevel(CoachViseme.wide), 2);
    expect(faceMouthLevel(CoachViseme.teeth), 2);
  });

  test('speakingFaceHint picks expect/praise/aha from text rules', () {
    expect(speakingFaceHint('Can you say it again?'), FaceExpression.expect);
    expect(speakingFaceHint('你准备好了吗？'), FaceExpression.expect);
    expect(speakingFaceHint('Great job!'), FaceExpression.praise);
    expect(
      speakingFaceHint('记住：动词后面加 -ing。'),
      FaceExpression.aha,
    );
    expect(speakingFaceHint('Hello everyone.'), isNull);
  });
}
