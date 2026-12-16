import 'dart:typed_data';
import 'dart:ui';

import 'package:common_learn_english/features/digital_human/domain/mia_body.dart';
import 'package:common_learn_english/features/digital_human/presentation/widgets/mia_arm.dart';
import 'package:common_learn_english/features/digital_human/presentation/widgets/mia_hand.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'the thumb mirrors, fingers spread, and a fist can extend its index independently',
    () async {
      const int width = 310;
      const int count = 6;
      final PictureRecorder recorder = PictureRecorder();
      final Canvas canvas = Canvas(recorder);
      for (int i = 0; i < count; i++) {
        final bool closed = i == 2 || i == 3;
        paintMiaHand(
          canvas,
          wrist: Offset(width * (i + .5), 345),
          side: i == 1 ? -1 : 1,
          angle: 0,
          pitch: i == 5 ? .9 : 0,
          roll: i == 4 ? 3.14159 : 0,
          curl: closed ? 1 : 0,
          indexCurl: i == 2 ? 1 : 0,
          thumbCurl: closed ? 1 : 0,
          spread: closed ? 0 : 1,
          scale: 1,
        );
      }
      final Picture picture = recorder.endRecording();
      final Image image = await picture.toImage(width * count, 370);
      try {
        final ByteData bytes = (await image.toByteData())!;
        bool opaque(int pose, int x, int y) =>
            bytes.getUint8(4 * (y * image.width + pose * width + x) + 3) > 128;
        int fingers(int pose) {
          int segments = 0;
          for (int x = 1; x < width; x++) {
            if (opaque(pose, x, 121) && !opaque(pose, x - 1, 121)) segments++;
          }
          return segments;
        }

        for (int i = 0; i < count; i++) {
          expect(opaque(i, 155, 345), isTrue, reason: 'wrist $i');
        }
        expect(fingers(0), 4);
        expect(fingers(1), 4);
        expect(fingers(2), 0);
        expect(fingers(3), 1);
        expect(opaque(0, 25, 217), isTrue);
        expect(opaque(0, 285, 217), isFalse);
        expect(opaque(1, 285, 217), isTrue);
        expect(opaque(4, 285, 217), isTrue);
        expect(opaque(0, 132, 42), isTrue);
        expect(opaque(5, 132, 42), isFalse);
      } finally {
        image.dispose();
        picture.dispose();
      }
    },
  );

  test(
    'skin follows the joints while the forearm lighting stays at the wrist',
    () async {
      const int stride = 310;
      final PictureRecorder recorder = PictureRecorder();
      final Canvas canvas = Canvas(recorder);
      for (int i = 0; i < 3; i++) {
        final double x = stride * (i + .5);
        // Line up the left palm and right dorsum at the same screen positions.
        final bool back = i == 1;
        final double curl = i == 2 ? 1 : 0;
        paintMiaHand(
          canvas,
          wrist: Offset(x, 345),
          elbow: Offset(x, 480),
          side: back ? 1 : -1,
          angle: 0,
          pitch: 0,
          roll: back ? 3.14159 : 0,
          curl: curl,
          indexCurl: curl,
          thumbCurl: curl,
          spread: 1 - curl,
          scale: 1,
        );
      }
      final Picture picture = recorder.endRecording();
      final Image image = await picture.toImage(stride * 3, 370);
      try {
        final ByteData rgba = (await image.toByteData())!;
        // Average a small patch to avoid depending on a single triangle edge.
        int channel(int hand, int x, int y, {int rgb = 1}) {
          int sum = 0;
          for (int dy = -1; dy <= 1; dy++) {
            for (int dx = -1; dx <= 1; dx++) {
              final int j =
                  4 * ((y + dy) * image.width + stride * hand + x + dx);
              expect(rgba.getUint8(j + 3), 255);
              sum += rgba.getUint8(j + rgb);
            }
          }
          return sum ~/ 9;
        }

        // Dorsal nail plate, inner flexion crease and palm under a closing fist.
        expect(
          channel(1, 176, 44, rgb: 2),
          greaterThan(channel(0, 176, 44, rgb: 2) + 8),
        );
        expect(channel(0, 175, 121), lessThan(channel(0, 175, 110) - 8));
        expect(channel(2, 155, 272), lessThan(channel(0, 155, 272) - 9));
        // The key light comes from the same side even when the wrist turns.
        for (final int x in <int>[128, 155, 182]) {
          expect(channel(0, x, 345), closeTo(channel(1, x, 345), 3));
        }
        expect(channel(0, 128, 345), greaterThan(channel(0, 182, 345) + 9));
      } finally {
        image.dispose();
        picture.dispose();
      }
    },
  );

  test(
    'the near hand only shades skin in its footprint and leaves no trail',
    () async {
      const Offset wrist = Offset(155, 345);
      Future<Uint8List> render({Offset? cover, double curl = 0}) =>
          _pixels(310, 370, (Canvas canvas) {
            paintMiaHand(
              canvas,
              wrist: wrist,
              side: 1,
              angle: 0,
              pitch: 0,
              roll: 0,
              curl: 0,
              indexCurl: 0,
              thumbCurl: 0,
              spread: 1,
              scale: 1,
              covering: cover == null ? null : _arm(cover, curl: curl),
              contact: 1,
            );
          });

      final Uint8List open = await render();
      final Uint8List touching = await render(cover: wrist);
      final Uint8List closed = await render(cover: wrist, curl: 1);
      final Uint8List apart = await render(cover: const Offset(870, 345));

      int changes = 0;
      int fingertipChanges = 0;
      for (int i = 0; i < open.length; i += 4) {
        if (touching[i + 3] != open[i + 3]) fail('shadow changed silhouette');
        if (open[i + 1] - touching[i + 1] > 9) changes++;
        if (i < 4 * 310 * 118 && closed[i + 1] - touching[i + 1] > 9) {
          fingertipChanges++;
        }
      }
      expect(changes, greaterThan(5000));
      expect(fingertipChanges, greaterThan(300));
      expect(apart, orderedEquals(open));
      expect(await render(), orderedEquals(open));
    },
  );

  test(
    'clasped hands keep their order through depth jitter and can swap sides',
    () async {
      final MiaArmLayer layer = MiaArmLayer();
      final PictureRecorder recorder = PictureRecorder();
      Canvas(recorder).drawColor(const Color(0xffceaf8c), BlendMode.src);
      final Picture picture = recorder.endRecording();
      final Image studio = await picture.toImage(32, 40);
      picture.dispose();
      try {
        Future<Uint8List> pose(double depth) =>
            _pixels(320, 320, (Canvas canvas) {
              canvas.translate(160 - 701, 0);
              layer.paint(canvas, const Size.square(1402), (
                left: _arm(const Offset(-16, 319), curl: .6),
                right: _arm(const Offset(16, 319), depth: depth),
                shift: 0.0,
                lift: 0.0,
              ), studio);
            });
        final Uint8List right = await pose(4);
        expect(await pose(-4), orderedEquals(right));
        final Uint8List left = await pose(-60);
        expect(await pose(4), orderedEquals(left));
        expect(left, isNot(orderedEquals(right)));
        expect(await pose(60), orderedEquals(right));
      } finally {
        layer.dispose();
        studio.dispose();
      }
    },
  );
}

MiaArm _arm(Offset wrist, {double curl = 0, double depth = 0}) => MiaArm(
  wrist + const Offset(0, 860),
  0,
  0,
  wrist + const Offset(0, 420),
  wrist,
  depth,
  0,
  0,
  0,
  curl,
  curl,
  curl,
  1 - curl,
  1,
);

Future<Uint8List> _pixels(
  int width,
  int height,
  void Function(Canvas) paint,
) async {
  final PictureRecorder recorder = PictureRecorder();
  paint(Canvas(recorder));
  final Picture picture = recorder.endRecording();
  final Image image = await picture.toImage(width, height);
  try {
    return (await image.toByteData())!.buffer.asUint8List();
  } finally {
    image.dispose();
    picture.dispose();
  }
}
