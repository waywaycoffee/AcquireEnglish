import 'dart:typed_data';
import 'dart:ui';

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
}
