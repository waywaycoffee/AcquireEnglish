import 'package:common_learn_english/features/daily_review/domain/daily_review.dart';
import 'package:common_learn_english/features/daily_review/presentation/review_source_interaction.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('reviewSourceIsReading detects reading episode ids', () {
    const ReviewSource reading = ReviewSource(
      key: 'w:1',
      kind: ReviewKind.word,
      question: 'forest',
      answer: '森林',
      english: 'He walked into the forest.',
      chinese: '',
      sourceLabel: '文章 · 阅读 · The Tale',
      episodeId: 'reading:doc-abc',
    );
    const ReviewSource video = ReviewSource(
      key: 'w:2',
      kind: ReviewKind.word,
      question: 'forest',
      answer: '森林',
      english: 'Deep in the forest.',
      chinese: '',
      sourceLabel: '视频 · Drama · Ep 3',
      episodeId: 'ep-999',
      time: '00:12:04',
    );
    expect(reviewSourceIsReading(reading), isTrue);
    expect(reviewSourceIsReading(video), isFalse);
  });

  test('hasLearnedEncounter ignores atlas-only labels', () {
    const ReviewSource atlas = ReviewSource(
      key: 'w:3',
      kind: ReviewKind.word,
      question: 'motivate',
      answer: '激励',
      english: '',
      chinese: '',
      sourceLabel: '插画词书',
    );
    const ReviewSource scene = ReviewSource(
      key: 'w:4',
      kind: ReviewKind.word,
      question: 'motivate',
      answer: '激励',
      english: 'You motivate me.',
      chinese: '你激励了我。',
      sourceLabel: '视频 · Friends · S01E02',
      episodeId: 'friends-s01e02',
      time: '00:03:21',
    );
    expect(atlas.hasLearnedEncounter, isFalse);
    expect(scene.hasLearnedEncounter, isTrue);
  });
}