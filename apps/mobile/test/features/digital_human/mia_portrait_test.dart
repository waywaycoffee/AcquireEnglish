import 'dart:ui' as ui;

import 'package:common_learn_english/features/digital_human/domain/coach_animation_timeline.dart';
import 'package:common_learn_english/features/digital_human/domain/mia_speech.dart';
import 'package:common_learn_english/features/digital_human/presentation/widgets/mia_face.dart';
import 'package:common_learn_english/features/digital_human/presentation/widgets/speech_actor.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'Mia renders a continuous torso and animated lips in a tall lesson',
    (tester) async {
      final speech = MiaSpeech();
      final key = GlobalKey();
      Widget stage(CoachViseme mouth) => MaterialApp(
        home: Center(
          child: RepaintBoundary(
            key: key,
            child: SizedBox(
              width: 120,
              height: 150,
              child: Builder(
                builder: (context) => MiaFace.forSpeaker(
                  context: context,
                  personaId: 'mia',
                  speech: speech,
                  mouth: mouth,
                  motion: CoachMotion.speaking,
                  fallback: const SizedBox.shrink(),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpWidget(stage(CoachViseme.closed));
      expect(find.byType(GestureActor), findsNothing);
      expect(find.byType(MiaFace), findsOneWidget);
      expect(find.byType(Image), findsOneWidget);
      for (var i = 0; i < 65 && find.byType(Image).evaluate().isNotEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(find.byType(Image), findsNothing);
      final mouthSamples = <int>[];
      for (final mouth in [CoachViseme.closed, CoachViseme.wide]) {
        await tester.pumpWidget(stage(mouth));
        await tester.pump(const Duration(milliseconds: 60));
        await tester.runAsync(() async {
          final boundary =
              key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final image = await boundary.toImage(pixelRatio: 4);
          try {
            final pixels = (await image.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            ))!;
            int channel(int x, int y, int c) =>
                pixels.getUint8((image.width * y + x) * 4 + c);
            // Transparent corner, blue blouse, and skin of the folded hands.
            expect(channel(8, 12, 3), 0);
            expect(channel(240, 432, 3), greaterThan(240));
            expect(channel(240, 432, 2), greaterThan(channel(240, 432, 0)));
            expect(channel(205, 552, 0), greaterThan(channel(205, 552, 2)));
            // The mouth interior should darken as Mia opens her mouth.
            var red = 0;
            for (var y = 177; y < 188; y++) {
              for (var x = 231; x < 245; x++) {
                red += channel(x, y, 0);
              }
            }
            mouthSamples.add(red ~/ 154);
          } finally {
            image.dispose();
          }
        });
      }
      expect(mouthSamples, hasLength(2));
      expect(mouthSamples.first - mouthSamples.last, greaterThan(30));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
