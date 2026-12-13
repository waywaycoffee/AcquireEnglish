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
    expect(sprite(CoachMotion.celebrating, CoachViseme.closed, 0).frame, 4);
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

  test('non-speech intents hold still across phase (no atlas loop)', () {
    for (final double phase in <double>[0, 0.25, 0.5, 0.75, 1]) {
      expect(
        coachAtlasFrame(
          motion: CoachMotion.idle,
          mouth: CoachViseme.closed,
          phase: phase,
        ),
        0,
      );
      expect(
        coachAtlasFrame(
          motion: CoachMotion.listening,
          mouth: CoachViseme.closed,
          phase: phase,
        ),
        6,
      );
      expect(
        coachAtlasFrame(
          motion: CoachMotion.thinking,
          mouth: CoachViseme.closed,
          phase: phase,
        ),
        7,
      );
      expect(
        coachAtlasFrame(
          motion: CoachMotion.encouraging,
          mouth: CoachViseme.closed,
          phase: phase,
        ),
        8,
      );
      expect(
        coachAtlasFrame(
          motion: CoachMotion.celebrating,
          mouth: CoachViseme.open,
          phase: phase,
        ),
        4,
      );
    }
  });

  test('follow-read score maps pass to celebrate and fail to encourage', () {
    expect(
      coachFollowReadReactionMotion(passed: true),
      CoachMotion.celebrating,
    );
    expect(
      coachFollowReadReactionMotion(passed: false),
      CoachMotion.encouraging,
    );
    expect(
      coachFollowReadReactionForScore(score: 92, passed: true),
      CoachMotion.celebrating,
    );
    expect(
      coachFollowReadReactionForScore(score: 75, passed: false),
      CoachMotion.celebrating,
    );
    expect(
      coachFollowReadReactionForScore(score: 55, passed: false),
      CoachMotion.encouraging,
    );
  });

  test('speech estimate cycles open/wide/rounded without closed holds', () {
    final CoachAnimationTimeline timeline = CoachAnimationTimeline.estimate(
      'Hello there friend',
      const Duration(milliseconds: 1200),
    );
    final Set<CoachViseme> shapes = timeline.cues
        .map((CoachMouthCue cue) => cue.shape)
        .toSet();
    expect(shapes.contains(CoachViseme.closed), isFalse);
    expect(shapes.contains(CoachViseme.open), isTrue);
    expect(shapes.contains(CoachViseme.wide), isTrue);
    expect(shapes.contains(CoachViseme.rounded), isTrue);
    expect(
      timeline.mouthAt(Duration.zero, playing: false),
      CoachViseme.closed,
    );
    expect(
      timeline.mouthAt(Duration.zero, playing: true),
      timeline.cues.first.shape,
    );
  });

  test('pulse approx speaking mouth never returns closed', () {
    for (final double phase in <double>[0, 0.2, 0.5, 0.8, 1.0]) {
      expect(
        coachApproxSpeakingMouth(phase),
        isNot(CoachViseme.closed),
      );
    }
  });
}
