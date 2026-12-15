import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:common_learn_english/features/digital_human/presentation/widgets/speech_actor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:common_learn_english/features/digital_human/domain/semantic_motion.dart';
import 'package:common_learn_english/features/digital_human/domain/coach_animation_timeline.dart';
import 'package:common_learn_english/features/digital_human/domain/mia_speech.dart';
import 'package:common_learn_english/features/phrases/domain/chunk_course.dart';
import 'package:common_learn_english/features/phrases/domain/chunk_practice.dart';
import 'package:common_learn_english/features/player/presentation/widgets/subtitle_chunk_highlight.dart';

void main() {
  testWidgets('thinking hand stays visible at the chin with lips unobscured', (
    tester,
  ) async {
    final key = GlobalKey();
    const face = Color(0xff283540);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: RepaintBoundary(
            key: key,
            child: const GestureActor(
              action: StageAction.think,
              cueId: 'think',
              reduced: false,
              face: ClipOval(child: ColoredBox(color: face)),
            ),
          ),
        ),
      ),
    );
    // Third keyframe of the 2.1 s gesture, with the wrist at the chin.
    await tester.pump(const Duration(milliseconds: 1260));
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final colors = await tester.runAsync(() async {
      final image = await boundary.toImage();
      try {
        final rgba = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        int at(int x, int y) => rgba.getUint32(4 * (image.width * y + x));
        return (at(71, 71), at(64, 48));
      } finally {
        image.dispose();
      }
    });
    expect(colors, (0xffc99fff, 0x283540ff));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'every authored pose paints through transitions and can be interrupted',
    (tester) async {
      for (final action in StageAction.values) {
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Center(
              child: GestureActor(
                action: action,
                cueId: action.name,
                reduced: false,
                face: const SizedBox(),
              ),
            ),
          ),
        );
        for (int i = 0; i < 9; i++) {
          await tester.pump(const Duration(milliseconds: 200));
          expect(tester.takeException(), isNull, reason: action.name);
        }
      }
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  test(
    'cue precedence, bilingual text, inflections, negation and boundaries',
    () {
      for (final pair in {
        'I picked up Spanish.': StageAction.listen,
        'Pick them up at school.': StageAction.drive,
        'Pick the pencil up.': StageAction.lift,
        'She looked after the baby.': StageAction.support,
        'She was looking for a hat.': StageAction.search,
        '洗餐具': StageAction.wash,
        '没赶上公交车': StageAction.support,
        '打开窗户。': StageAction.open,
        'Please do not open it.': StageAction.support,
        '我们一起去散步。': StageAction.walk,
        'She drank tea.': StageAction.drink,
      }.entries) {
        expect(motionCues(pair.key).first.action, pair.value, reason: pair.key);
      }
      expect(motionCues('business readiness driveway'), isEmpty);
      expect(motionCues('读书，然后喝水。').map((c) => c.action), [
        StageAction.read,
        StageAction.drink,
      ]);
    },
  );
  test('motion follows changing speech and resets', () {
    final speech = MiaSpeech()..prepare('Walk. Drink.');
    expect(speech.actionAt(0), StageAction.walk);
    expect(speech.actionAt(.85), StageAction.drink);
    speech.stop();
    expect(speech.actionAt(.5), isNull);
  });
  test('custom senses, source sentence, split marks and targeted dialogue', () {
    const a = ChunkSense(
      'a',
      'turn off',
      '关掉',
      home,
      'It is bright.',
      '[Turn off] the light.',
      'What?',
      cues: ['light'],
    );
    const b = ChunkSense(
      'b',
      'turn off',
      '拐弯',
      travel,
      'We are driving.',
      '[Turn off] the road.',
      'Where?',
      cues: ['road'],
    );
    final lib = ChunkLibrary([a, b]);
    const text = 'We turned the light off. Turn off the road.';
    expect(sourceForSense(text, a, lib), 'We turned the light off.');
    expect(sourceForSense(text, b, lib), 'Turn off the road.');
    expect(
      SubtitleChunkHighlighter(
        [],
        includeCourse: true,
        courseLibrary: lib,
      ).marksForLine(text).map((m) => m.startToken),
      [1, 4, 5],
    );
    expect(coversLessons(text, [a, b], lib), isTrue);
    expect(coversLessons(a.example, [a, b], lib), isFalse);
    expect(tutorPlan([a], support: true), contains('A2'));
    expect(tutorPlan([a], support: false), isNot(contains('A2')));
  });

  testWidgets('body follows arbitrary speech without course data', (
    tester,
  ) async {
    final speech = MiaSpeech();
    await tester.pumpWidget(
      MaterialApp(
        home: SpeechActor(
          speech: speech,
          motion: CoachMotion.speaking,
          face: const SizedBox(),
        ),
      ),
    );
    for (final item in {
      'Please drink some water.': StageAction.drink,
      '打开窗户。': StageAction.open,
      'I picked up Spanish.': StageAction.listen,
      'Pick the pencil up.': StageAction.lift,
    }.entries) {
      speech.prepare(item.key);
      speech.word(
        item.key.contains('drink')
            ? 7
            : item.key.contains('picked')
            ? 2
            : 0,
      );
      await tester.pump(const Duration(milliseconds: 30));
      expect(
        tester.widget<GestureActor>(find.byType(GestureActor)).action,
        item.value,
      );
    }
    speech.stop();
    await tester.pump();
    expect(
      tester.widget<GestureActor>(find.byType(GestureActor)).action,
      StageAction.explain,
    );
    await tester.pumpWidget(const SizedBox());
  });
}
