import 'package:common_learn_english/features/digital_human/domain/coach_animation_timeline.dart';
import 'package:common_learn_english/features/digital_human/domain/mia_body_cues.dart';
import 'package:common_learn_english/features/digital_human/domain/semantic_motion.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late MiaBodyCues cues;

  setUp(() => cues = MiaBodyCues());

  MiaBodyBeat sample(
    double t, {
    int turn = 1,
    bool phoneCall = false,
    CoachMotion motion = CoachMotion.speaking,
    bool active = true,
    bool voiced = true,
    bool question = false,
    bool praise = false,
    StageAction? action,
  }) => cues.sample(
    t,
    turn: turn,
    phoneCall: phoneCall,
    motion: motion,
    active: active,
    voiced: voiced,
    question: question,
    praise: praise,
    semantic: action,
  );

  test('phone replies usually rest, with at most one light or larger beat', () {
    int resting = 0;
    int light = 0;
    int broad = 0;
    int serial = 0;
    for (int turn = 1; turn <= 32; turn++) {
      double peak = 0;
      for (int frame = 0; frame < 180; frame++) {
        final MiaBodyBeat beat = sample(
          turn * 8 + frame / 30,
          phoneCall: true,
          turn: turn,
          voiced: frame % 6 != 0,
        );
        if (beat.weight > peak) peak = beat.weight;
        expect(beat.serial - serial, inInclusiveRange(0, 1));
      }
      if (peak == 0) {
        resting++;
      } else if (peak < .4) {
        light++;
      } else {
        broad++;
      }
      serial = light + broad;
    }
    expect(resting, greaterThan(16));
    expect(broad, greaterThan(0));
    expect(light, greaterThan(broad));
  });

  test('phone interruptions lower hands without a new listening gesture', () {
    sample(0, phoneCall: true);
    sample(4, phoneCall: true, turn: 2);
    sample(4.6, phoneCall: true, turn: 2);
    final MiaBodyBeat peak = sample(5.4, phoneCall: true, turn: 2);
    expect(peak.weight, greaterThan(0));
    double previous = peak.weight;
    for (int frame = 0; frame < 120; frame++) {
      final MiaBodyBeat beat = sample(
        5.41 + frame / 30,
        phoneCall: true,
        turn: 3,
        motion: frame < 60 ? CoachMotion.listening : CoachMotion.thinking,
        active: false,
        voiced: false,
      );
      expect(beat.serial, peak.serial);
      expect(beat.weight, lessThanOrEqualTo(previous));
      previous = beat.weight;
    }
    expect(previous, 0);
  });

  test('short expressions win over the nouns inside them', () {
    for (final MapEntry<String, StageAction> item in <String, StageAction>{
      'Good morning!': StageAction.welcome,
      '下次见': StageAction.welcome,
      'Look at the picture.': StageAction.point,
      '看这张图': StageAction.point,
      'Your turn!': StageAction.listen,
      'Repeat after me.': StageAction.listen,
      'Thumbs up!': StageAction.cheer,
      'Good job.': StageAction.cheer,
      'Do not point.': StageAction.support,
      'Look at the sky.': StageAction.search,
    }.entries) {
      expect(motionCues(item.key).single.action, item.value, reason: item.key);
    }
  });

  for (final int fps in <int>[30, 60]) {
    test('every cue reaches, holds and releases once at $fps fps', () {
      for (final StageAction action in StageAction.values) {
        cues = MiaBodyCues();
        double previous = 0;
        int fullFrames = 0;
        for (int frame = 0; frame <= fps * 2.3; frame++) {
          final MiaBodyBeat beat = sample(frame / fps, action: action);
          expect(beat.serial, 1);
          expect(beat.weight, inInclusiveRange(0.0, 1.0));
          expect((beat.weight - previous).abs(), lessThan(.16));
          if (beat.weight == 1) fullFrames++;
          previous = beat.weight;
        }
        expect(fullFrames, greaterThan(.50 * fps), reason: action.name);
        expect(previous, 0.0);
      }
    });

    test('dense phrases leave space between gestures at $fps fps', () {
      final Set<int> seen = <int>{};
      for (int i = 0; i < fps * 4; i++) {
        final MiaBodyBeat beat = sample(
          i / fps,
          action:
              StageAction.values[(i * 12 ~/ fps) % StageAction.values.length],
        );
        seen.add(beat.serial);
      }
      expect(seen.length, 4);
    });
  }

  test('actual speech wins over leading silence and a short pause', () {
    expect(sample(0, voiced: false, action: StageAction.point).action, isNull);
    expect(sample(.3, action: StageAction.read).action, StageAction.read);
    sample(.7, action: StageAction.read);
    expect(sample(.86, voiced: false).serial, 1);
    expect(sample(.91, action: StageAction.read).weight, 1.0);
    expect(sample(1.6, action: StageAction.point).action, StageAction.point);
    sample(1.95, action: StageAction.point);
    sample(2.25, voiced: false);
    expect(sample(2.62, voiced: false).action, isNull);
    expect(sample(2.65, action: StageAction.welcome).serial, 3);
  });

  test('live closures do not retrigger hands; a stop cancels a reach', () {
    final MiaBodyBeat start = sample(0);
    sample(.10, active: false, voiced: false);
    expect(sample(.13).serial, start.serial);
    sample(.18, active: false, voiced: false);
    expect(sample(.21).serial, start.serial);
    final MiaBodyBeat stopped = sample(.22, turn: 2, active: false);
    expect(sample(.3, turn: 2, active: false).weight, lessThan(stopped.weight));
    expect(sample(.61, turn: 2, active: false).action, isNull);
  });

  test('feedback for one short word finishes unless interrupted', () {
    expect(sample(0, praise: true).action, StageAction.cheer);
    sample(.20, active: false);
    expect(sample(.46, active: false).weight, 1.0);
    expect(sample(.90, active: false).weight, 0.0);
    expect(sample(1, turn: 2, question: true).action, StageAction.open);
    sample(1.6, turn: 2, question: true);
    sample(1.7, turn: 3, active: false);
    expect(sample(1.9, turn: 3, active: false).weight, lessThan(.5));
    expect(sample(2.1, turn: 3, active: false).action, isNull);
  });

  test('reaction interrupts a sentence and settles without looping', () {
    sample(0, action: StageAction.welcome);
    double seconds = .2;
    for (final MapEntry<CoachMotion, StageAction> item
        in <CoachMotion, StageAction>{
          CoachMotion.listening: StageAction.listen,
          CoachMotion.thinking: StageAction.think,
          CoachMotion.celebrating: StageAction.cheer,
          CoachMotion.encouraging: StageAction.support,
        }.entries) {
      final MiaBodyBeat onset = sample(seconds, motion: item.key);
      expect(onset.action, item.value);
      expect(sample(seconds + .6, motion: item.key).weight, 1);
      final MiaBodyBeat settled = sample(seconds + 7, motion: item.key);
      expect(settled.action, isNull);
      expect(settled.serial, onset.serial);
      seconds += 8;
    }
  });

  test('neutral beats alternate; a new turn or clock resets immediately', () {
    expect(sample(0).side, 1.0);
    expect(sample(.6).weight, lessThan(1.0));
    expect(sample(1.9).action, isNull);
    expect(sample(2.6).side, -1.0);
    expect(sample(2.61, turn: 2, action: StageAction.point).side, 1.0);
    expect(
      sample(.1, turn: 2, action: StageAction.drink).action,
      StageAction.drink,
    );
  });
}
