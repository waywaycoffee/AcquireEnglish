import 'package:common_learn_english/features/digital_human/domain/coach_animation_timeline.dart';
import 'package:common_learn_english/features/digital_human/domain/mia_speech.dart';
import 'package:common_learn_english/features/digital_human/presentation/widgets/coach_avatar_stage.dart';
import 'package:common_learn_english/features/digital_human/presentation/widgets/face_grid_avatar.dart';
import 'package:common_learn_english/features/digital_human/presentation/widgets/mia_face.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget stage(
    String id, {
    MiaSpeech? speech,
    bool reduce = false,
    bool paused = false,
  }) => MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: reduce),
      child: Center(
        child: SizedBox(
          width: 240,
          height: 120,
          child: CoachAvatarStage(
            pulse: const AlwaysStoppedAnimation(.5),
            imageAsset: 'assets/img/digital_human/$id.webp',
            speech: speech,
            paused: paused,
            speaking: true,
            listening: false,
            label: 'Coach · 听你说',
            mouth: CoachViseme.wide,
          ),
        ),
      ),
    ),
  );

  testWidgets(
    'no speech, pause and reduced motion keep the original face grid',
    (tester) async {
      for (final screen in [
        stage('mia'),
        stage('mia', speech: MiaSpeech(), paused: true),
        stage('mia', speech: MiaSpeech(), reduce: true),
        stage('emma', speech: MiaSpeech(), reduce: true),
        stage('ryan', speech: MiaSpeech(), paused: true),
      ]) {
        await tester.pumpWidget(screen);
        expect(find.byType(MiaFace), findsNothing);
        expect(find.byType(ClipOval), findsOneWidget);
        expect(find.byType(FaceGridAvatar), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'each portrait loads its own phonemes and releases the grid fallback',
    (tester) async {
      final speech = MiaSpeech()
        ..prepare('Hello!')
        ..duration(const Duration(seconds: 4));
      for (final id in kFaceGridChars) {
        await tester.pumpWidget(stage(id, speech: speech));
        final face = tester.widget<MiaFace>(find.byType(MiaFace));
        expect(face.personaId, id);
        expect(
          find.ancestor(
            of: find.byType(MiaFace),
            matching: find.byType(ClipOval),
          ),
          id == 'mia' ? findsNothing : findsOneWidget,
          reason: id,
        );
        for (
          var i = 0;
          i < 50 && find.byType(FaceGridAvatar).evaluate().isNotEmpty;
          i++
        ) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 15)),
          );
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(find.byType(FaceGridAvatar), findsNothing, reason: id);
        speech.position(const Duration(milliseconds: 600));
        await tester.pump(const Duration(milliseconds: 33));
        expect(tester.takeException(), isNull, reason: id);
      }
      await tester.pumpWidget(const SizedBox());
    },
  );
}
