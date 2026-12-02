import 'dart:ui';

import 'package:common_learn_english/features/digital_human/domain/scene_word_label.dart';
import 'package:common_learn_english/features/digital_human/domain/scene_word_label_layout.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Size measure(SceneWordLabel label) {
    final String text = label.chinese.isEmpty
        ? label.word
        : '${label.word} · ${label.chinese}';
    return Size(20 + text.length * 7.2, 26);
  }

  test('clustered anchors produce non-overlapping chip rects', () {
    final List<SceneWordLabel> labels = <SceneWordLabel>[
      const SceneWordLabel(
        word: 'laptop',
        chinese: '笔记本电脑',
        anchorX: 0.52,
        anchorY: 0.48,
      ),
      const SceneWordLabel(
        word: 'notebook',
        chinese: '笔记本',
        anchorX: 0.54,
        anchorY: 0.50,
      ),
      const SceneWordLabel(
        word: 'stand',
        chinese: '支架',
        anchorX: 0.55,
        anchorY: 0.52,
      ),
      const SceneWordLabel(
        word: 'desk',
        chinese: '桌子',
        anchorX: 0.50,
        anchorY: 0.55,
      ),
      const SceneWordLabel(
        word: 'bottle',
        chinese: '瓶子',
        anchorX: 0.58,
        anchorY: 0.53,
      ),
      const SceneWordLabel(
        word: 'cable',
        chinese: '线缆',
        anchorX: 0.56,
        anchorY: 0.56,
      ),
      const SceneWordLabel(
        word: 'phone',
        chinese: '手机',
        anchorX: 0.53,
        anchorY: 0.57,
      ),
    ];

    final List<PlacedSceneWordLabel> placed = layoutSceneWordLabels(
      labels: labels,
      canvasSize: const Size(360, 270),
      measure: measure,
      gap: 6,
      padding: const EdgeInsetsLike(8, 8, 8, 56),
    );

    expect(placed, hasLength(7));
    for (int i = 0; i < placed.length; i++) {
      for (int j = i + 1; j < placed.length; j++) {
        final Rect a = placed[i].rect.inflate(3);
        final Rect b = placed[j].rect.inflate(3);
        expect(
          a.overlaps(b),
          isFalse,
          reason:
              '${placed[i].label.word} overlaps ${placed[j].label.word}: '
              '${placed[i].rect} vs ${placed[j].rect}',
        );
      }
      expect(placed[i].rect.left, greaterThanOrEqualTo(8 - 0.01));
      expect(placed[i].rect.top, greaterThanOrEqualTo(8 - 0.01));
      expect(placed[i].rect.right, lessThanOrEqualTo(360 - 8 + 0.01));
      expect(placed[i].rect.bottom, lessThanOrEqualTo(270 - 56 + 0.01));
    }
  });

  test('empty labels return empty placement', () {
    expect(
      layoutSceneWordLabels(
        labels: const <SceneWordLabel>[],
        canvasSize: const Size(100, 100),
        measure: measure,
      ),
      isEmpty,
    );
  });
}
