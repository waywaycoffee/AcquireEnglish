import 'package:flutter_test/flutter_test.dart';

import '../../../lib/features/digital_human/domain/coach_animation_timeline.dart';
import '../../../lib/features/digital_human/presentation/widgets/cartoon_coach_sprite.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('fixed actions and visemes select matching atlas cells', () {
    CartoonCoachSprite sprite(
      CoachMotion motion,
      CoachViseme mouth,
      double phase,
    ) => CartoonCoachSprite(
      asset: '',
      motion: motion,
      mouth: mouth,
      phase: phase,
    );
    expect(sprite(CoachMotion.idle, CoachViseme.open, 0).frame, 0);
    expect(sprite(CoachMotion.listening, CoachViseme.closed, 0).frame, 6);
    expect(sprite(CoachMotion.thinking, CoachViseme.closed, 0).frame, 7);
    expect(sprite(CoachMotion.encouraging, CoachViseme.closed, 0).frame, 8);
    expect(
      sprite(CoachMotion.speaking, CoachViseme.closed, 0).frame,
      CoachViseme.closed.index,
    );
    expect(
      sprite(CoachMotion.speaking, CoachViseme.open, 0).frame,
      CoachViseme.open.index,
    );
    expect(
      sprite(CoachMotion.speaking, CoachViseme.wide, 0).frame,
      CoachViseme.wide.index,
    );
    expect(
      sprite(CoachMotion.speaking, CoachViseme.rounded, 0).frame,
      CoachViseme.rounded.index,
    );
  });

  test('idle and listen loops walk existing action frames with phase', () {
    expect(
      coachAtlasFrame(
        motion: CoachMotion.idle,
        mouth: CoachViseme.closed,
        phase: 0,
      ),
      0,
    );
    expect(
      coachAtlasFrame(
        motion: CoachMotion.idle,
        mouth: CoachViseme.closed,
        phase: 0.4,
      ),
      5,
    );
    expect(
      coachAtlasFrame(
        motion: CoachMotion.listening,
        mouth: CoachViseme.closed,
        phase: 1,
      ),
      4,
    );
    expect(
      coachAtlasFrame(
        motion: CoachMotion.encouraging,
        mouth: CoachViseme.closed,
        phase: 0.5,
      ),
      2,
    );
  });

  test('speech estimate cycles open mouth shapes for continuous lips', () {
    final CoachAnimationTimeline timeline = CoachAnimationTimeline.estimate(
      'Hello there friend',
      const Duration(milliseconds: 1200),
    );
    final Set<CoachViseme> shapes = timeline.cues
        .map((CoachMouthCue cue) => cue.shape)
        .toSet();
    expect(shapes.contains(CoachViseme.closed), isTrue);
    expect(shapes.contains(CoachViseme.open), isTrue);
    expect(
      shapes.contains(CoachViseme.wide) || shapes.contains(CoachViseme.rounded),
      isTrue,
    );
  });
}
