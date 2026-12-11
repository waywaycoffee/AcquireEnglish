import 'package:flutter_test/flutter_test.dart';
import '../../../lib/features/digital_human/domain/coach_animation_timeline.dart';

void main() {
  test('mouth follows audio time, pauses, gaps and seeks', () {
    final CoachAnimationTimeline timeline = CoachAnimationTimeline(
      const <CoachMouthCue>[
        CoachMouthCue(startMs: 100, endMs: 200, shape: CoachViseme.open),
        CoachMouthCue(startMs: 250, endMs: 400, shape: CoachViseme.rounded),
      ],
    );
    expect(
      timeline.mouthAt(const Duration(milliseconds: 150), playing: true),
      CoachViseme.open,
    );
    expect(
      timeline.mouthAt(const Duration(milliseconds: 150), playing: false),
      CoachViseme.closed,
    );
    expect(
      timeline.mouthAt(const Duration(milliseconds: 220), playing: true),
      CoachViseme.closed,
    );
    expect(
      timeline.mouthAt(const Duration(milliseconds: 300), playing: true),
      CoachViseme.rounded,
    );
    expect(
      timeline.mouthAt(const Duration(seconds: 1), playing: true),
      CoachViseme.closed,
    );
  });

  test('estimated mouth cues include wide beats for readable jaw drop', () {
    final CoachAnimationTimeline timeline = CoachAnimationTimeline.estimate(
      'Congratulations everyone',
      const Duration(seconds: 2),
    );
    expect(timeline.cues, isNotEmpty);
    expect(
      timeline.cues.any((CoachMouthCue cue) => cue.shape == CoachViseme.wide),
      isTrue,
    );
    expect(
      timeline.cues.any((CoachMouthCue cue) => cue.shape == CoachViseme.closed),
      isTrue,
    );
    expect(timeline.cues.last.endMs, 2000);
    final CoachAnimationTimeline short = CoachAnimationTimeline.estimate(
      '',
      Duration.zero,
    );
    expect(short.cues, isNotEmpty);
    expect(short.cues.last.endMs, 400);
  });

  test('chinese lines do not slam the mouth shut every two characters', () {
    const String text = '看着眼前这些东西，用自己的话跟我说一说。';
    final CoachAnimationTimeline timeline = CoachAnimationTimeline.estimate(
      text,
      const Duration(seconds: 6),
    );
    final int closed = timeline.cues
        .where((CoachMouthCue cue) => cue.shape == CoachViseme.closed)
        .length;
    expect(closed, lessThan(6));
    expect(
      timeline.cues.any((CoachMouthCue cue) => cue.shape == CoachViseme.wide ||
          cue.shape == CoachViseme.open),
      isTrue,
    );
  });

  test('rejects overlapping cues', () {
    expect(
      () => CoachAnimationTimeline(const <CoachMouthCue>[
        CoachMouthCue(startMs: 0, endMs: 100, shape: CoachViseme.open),
        CoachMouthCue(startMs: 90, endMs: 200, shape: CoachViseme.wide),
      ]),
      throwsArgumentError,
    );
  });
}
