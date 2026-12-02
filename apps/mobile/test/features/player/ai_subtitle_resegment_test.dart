import 'package:common_learn_english/features/player/presentation/ai_subtitle_resegment.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('shadowing limits follow CEFR word and duration budgets', () {
    expect(
      ShadowingSegmentationLevel.values.map((level) => level.limit).toList(),
      <int>[5, 8, 12, 18, 24, 32],
    );
    expect(
      ShadowingSegmentationLevel.values
          .map((level) => level.preferredMax)
          .toList(),
      <int>[4, 6, 9, 14, 20, 28],
    );
    expect(
      ShadowingSegmentationLevel.values
          .map((level) => level.maxVocabHighlights)
          .toList(),
      <int>[1, 1, 2, 2, 3, 4],
    );
    expect(
      ShadowingSegmentationLevel.fromCefr('B1'),
      ShadowingSegmentationLevel.l3,
    );
    expect(
      ShadowingSegmentationLevel.fromCefr('C2').cefrLabel,
      'C1',
    );
  });

  test('resolve prefers the shorter of learner vs content CEFR', () {
    expect(
      ShadowingSegmentationLevel.resolve(
        learnerCefr: 'A1',
        contentCefr: 'B2',
      ),
      ShadowingSegmentationLevel.l1,
    );
    expect(
      ShadowingSegmentationLevel.resolve(
        learnerCefr: 'C1',
        contentCefr: 'A2',
      ),
      ShadowingSegmentationLevel.l2,
    );
    expect(
      ShadowingSegmentationLevel.resolve(
        learnerCefr: 'B1',
        vocabularyEstimate: 100,
      ),
      ShadowingSegmentationLevel.l0,
    );
  });

  test('contractions, numbers and punctuation keep their word counts', () {
    expect(countShadowingWords("You're right: 1,000.5 isn’t 27."), 5);
  });
}
