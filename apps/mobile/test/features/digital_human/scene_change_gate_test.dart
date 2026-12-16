import 'dart:io';
import 'dart:math' as math;

import 'package:common_learn_english/features/digital_human/domain/scene_change_gate.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  late Directory temp;
  late File shot;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('mia-scene-');
    shot = File('${temp.path}/frame.jpg');
  });
  tearDown(() => temp.delete(recursive: true));

  Future<SceneSignature> sample(img.Image image, {int quality = 95}) async {
    await shot.writeAsBytes(img.encodeJpg(image, quality: quality));
    final SceneSignature? signature = await sceneSignature(shot.path);
    expect(signature, isNotNull);
    return signature!;
  }

  test(
    'a missing or truncated shot can be retried without changing the baseline',
    () async {
      expect(await sceneSignature(shot.path), isNull);
      await shot.writeAsBytes(<int>[0xff, 0xd8, 0xff, 0xe0, 0]);
      expect(await sceneSignature(shot.path), isNull);
      final SceneSignature first = await sample(_room());
      expect(sceneChanged(null, first), isTrue);
      expect(sceneChanged(first, await sample(_room())), isFalse);
    },
  );

  test(
    'exposure, JPEG noise and a small camera shake do not trigger recognition',
    () async {
      final SceneSignature baseline = await sample(_room());
      final SceneSignature brighter = await sample(
        _room(light: 37, gain: 1.15),
      );
      final SceneSignature moved = await sample(
        _room(dx: 4, dy: -3, noise: 12, light: -21),
        quality: 55,
      );
      expect(sceneChanged(baseline, brighter), isFalse);
      expect(sceneChanged(baseline, moved), isFalse);
      expect(sceneChanged(moved, baseline), isFalse);
    },
  );

  test(
    'a small item appearing and disappearing triggers even at equal luma',
    () async {
      final SceneSignature empty = await sample(_room());
      final img.Image item = _room();
      // Same Y as the neutral wall. This item covers only 1% of the frame.
      img.fillRect(
        item,
        x1: 160,
        y1: 100,
        x2: 191,
        y2: 123,
        color: img.ColorRgb8(220, 120, 20),
      );
      final SceneSignature visible = await sample(item);
      expect(sceneChanged(empty, visible), isTrue);
      expect(sceneChanged(visible, empty), isTrue);
    },
  );

  test('skipped frames cannot hide a gradual local change', () async {
    final SceneSignature baseline = await sample(_room());
    SceneSignature previous = baseline;
    for (final int shade in <int>[140, 160, 180]) {
      final img.Image frame = _room();
      img.fillRect(
        frame,
        x1: 160,
        y1: 100,
        x2: 199,
        y2: 129,
        color: img.ColorRgb8(shade, shade, shade),
      );
      final SceneSignature next = await sample(frame);
      expect(sceneChanged(previous, next), isFalse);
      previous = next;
    }
    expect(sceneChanged(baseline, previous), isTrue);
  });

  test(
    'moving to a different view triggers despite a similar colour histogram',
    () async {
      final img.Image room = _room();
      final SceneSignature before = await sample(room);
      expect(
        sceneChanged(before, await sample(img.flipHorizontal(room))),
        isTrue,
      );
    },
  );
}

img.Image _room({
  int dx = 0,
  int dy = 0,
  int noise = 0,
  int light = 0,
  double gain = 1,
}) {
  final img.Image room = img.Image(width: 320, height: 240);
  final math.Random jitter = math.Random(17);
  for (final img.Pixel pixel in room) {
    final int x = pixel.x - dx;
    final int y = pixel.y - dy;
    // A wall, a bright window with dark mullions, and a desk.
    final bool window = x >= 22 && x < 125 && y >= 22 && y < 160;
    final int value = window
        ? (x % 34 < 5 || y % 40 < 4 ? 34 : 210)
        : (y >= 173 ? 58 : 120);
    final int grey =
        ((value - 120) * gain +
                120 +
                light +
                jitter.nextInt(2 * noise + 1) -
                noise)
            .round()
            .clamp(0, 255);
    pixel.setRgb(grey, grey, grey);
  }
  return room;
}
