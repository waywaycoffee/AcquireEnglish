import 'dart:ui' as ui;

import 'package:common_learn_english/features/digital_human/domain/coach_animation_timeline.dart';
import 'package:common_learn_english/features/digital_human/domain/mia_speech.dart';
import 'package:common_learn_english/features/digital_human/presentation/widgets/mia_face.dart';
import 'package:common_learn_english/features/digital_human/presentation/widgets/speech_actor.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Mia animates her lips, raises a hand and returns to rest', (
    tester,
  ) async {
    final speech = MiaSpeech();
    final key = GlobalKey();
    Widget stage(CoachViseme mouth) => MaterialApp(
      home: Center(
        child: RepaintBoundary(
          key: key,
          child: SizedBox(
            width: 120,
            height: 120,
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
          expect(channel(240, 314, 3), greaterThan(240));
          expect(channel(240, 314, 2), greaterThan(channel(240, 314, 0)));
          int skin(int left, int top, int right, int bottom) {
            int count = 0;
            for (int y = top; y < bottom; y += 3) {
              for (int x = left; x < right; x += 3) {
                if (channel(x, y, 3) > 190 &&
                    channel(x, y, 0) > channel(x, y, 2) + 35)
                  count++;
              }
            }
            return count;
          }

          expect(skin(150, 338, 330, 462), greaterThan(170));
          // The mouth interior should darken as Mia opens her mouth.
          var red = 0;
          for (var y = 142; y < 151; y++) {
            for (var x = 231; x < 245; x++) {
              red += channel(x, y, 0);
            }
          }
          mouthSamples.add(red ~/ 126);
        } finally {
          image.dispose();
        }
      });
    }
    expect(mouthSamples, hasLength(2));
    expect(mouthSamples.first - mouthSamples.last, greaterThan(30));
    Future<int> handAboveShoulder() async {
      final pixels = await tester.runAsync(() async {
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 2);
        try {
          final data = (await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          int count = 0;
          for (int y = 32; y < 127; y++) {
            for (int x = 176; x < 240; x++) {
              final int i = 4 * (y * image.width + x);
              if (data.getUint8(i + 3) > 185 &&
                  data.getUint8(i) > data.getUint8(i + 2) + 35)
                count++;
            }
          }
          return count;
        } finally {
          image.dispose();
        }
      });
      return pixels!;
    }

    // Use the actual speech clock and phrase compiler, not a gesture override.
    await tester.pumpWidget(stage(CoachViseme.closed));
    speech.prepare('Good morning!');
    speech.duration(const Duration(seconds: 20));
    speech.position(const Duration(milliseconds: 450));
    for (int i = 0; i < 17; i++) {
      await tester.pump(const Duration(milliseconds: 40));
    }
    expect(await handAboveShoulder(), greaterThan(280));
    speech.stop();
    for (int i = 0; i < 18; i++) {
      await tester.pump(const Duration(milliseconds: 40));
    }
    expect(await handAboveShoulder(), lessThan(20));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
