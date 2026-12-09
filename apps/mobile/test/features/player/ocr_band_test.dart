import 'dart:typed_data';

import 'package:common_learn_english/features/player/presentation/ocr_subtitle_sampler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  test('cropBand keeps only the chosen vertical slice', () {
    final img.Image canvas = img.Image(width: 120, height: 240);
    img.fill(canvas, color: img.ColorRgb8(255, 255, 255));
    // Grey band where the burned-in subtitle would sit.
    img.fillRect(
      canvas,
      x1: 0,
      y1: 96,
      x2: 119,
      y2: 143,
      color: img.ColorRgb8(90, 90, 90),
    );

    final img.Image? band = img.decodeImage(
      OcrSubtitleSampler.cropBand(
        img.encodeJpg(canvas, quality: 95),
        0.4,
        0.6,
      ),
    );

    expect(band, isNotNull);
    expect(band!.width, 120);
    // 0.4 → 0.6 of 240px is 48px tall.
    expect(band.height, closeTo(48, 1));
    // The first row is inside the grey subtitle band.
    expect(band.getPixel(10, 2).r, lessThan(200));
  });

  test('cropBand falls back to the whole frame on bad input', () {
    final Uint8List notAnImage = Uint8List.fromList(<int>[1, 2, 3, 4]);
    expect(OcrSubtitleSampler.cropBand(notAnImage, 0.5, 1.0), notAnImage);
  });

  test('default band is still the bottom slice', () {
    final OcrSubtitleSampler sampler = OcrSubtitleSampler();
    expect(sampler.bandTopRatio, closeTo(0.52, 0.001));
    expect(sampler.bandBottomRatio, 1.0);
  });
}