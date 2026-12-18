import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:common_learn_english/features/word_guard/presentation/fx/forest_burst.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'burst reaches all corners offline, accepts late atlas and clears',
    () async {
      final ValueNotifier<double> clock = ValueNotifier<double>(.16);
      addTearDown(clock.dispose);
      final Map<String, ui.Image> sheets = <String, ui.Image>{};
      final ForestBurst effect = ForestBurst(clock, 0, Colors.amber, sheets);
      Future<Uint8List> render([CustomPainter? painter]) async {
        final ui.PictureRecorder recorder = ui.PictureRecorder();
        (painter ?? effect).paint(Canvas(recorder), const Size(120, 240));
        final ui.Picture picture = recorder.endRecording();
        final ui.Image frame = await picture.toImage(120, 240);
        final ByteData? pixels = await frame.toByteData();
        frame.dispose();
        picture.dispose();
        return pixels!.buffer.asUint8List();
      }

      final flash = ForestFlash(effect);
      clock.value = .08;
      final peak = await render(flash);
      for (final pixel in [0, 119, 120 * 120 + 60, 120 * 240 - 1]) {
        expect(peak[pixel * 4 + 3], closeTo(153, 1));
      }
      clock.value = .33;
      expect(await render(flash), everyElement(0));
      clock.value = .16;
      final Uint8List offline = await render();
      for (final int index in <int>[0, 119, 239 * 120, 240 * 120 - 1]) {
        expect(offline[index * 4 + 3], greaterThan(0));
      }
      final ui.PictureRecorder recorder = ui.PictureRecorder();
      Canvas(recorder).drawColor(Colors.pink, BlendMode.src);
      final ui.Picture picture = recorder.endRecording();
      final ui.Image atlas = await picture.toImage(100, 100);
      picture.dispose();
      addTearDown(atlas.dispose);
      sheets['aurora'] = atlas;
      expect(await render(), isNot(orderedEquals(offline)));
      clock.value = ForestBurst.duration;
      expect(await render(), everyElement(0));
    },
  );
}
