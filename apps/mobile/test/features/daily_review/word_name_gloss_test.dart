import 'package:common_learn_english/features/daily_review/domain/daily_review.dart';
import 'package:common_learn_english/features/daily_review/domain/review_gloss.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('name and acronym have different senses', () {
    String meaning(String sentence) => reviewGloss(
      ReviewSource(
        key: '1',
        kind: ReviewKind.word,
        question: 'alice',
        answer: '计算机缩写',
        english: 'alice',
        chinese: '',
        sourceLabel: '',
        exampleEn: sentence,
      ),
      '计算机缩写',
    );
    expect(meaning('Alice is here.'), contains('爱丽丝'));
    expect(meaning('Start ALICE.'), '计算机缩写');
  });
}
