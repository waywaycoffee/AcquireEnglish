import 'package:flutter_test/flutter_test.dart';
import '../lib/features/reading/domain/companion_dialogue.dart';

void main() {
  test(
    'review filler and stray speech without blocking help or short answers',
    () {
      for (final line in ['嗯。', '一台iPhone。', '然后那个。', '隔壁今天在修门。']) {
        expect(reviewReadingTranscript(line), isTrue, reason: line);
      }
      for (final line in [
        '不知道。',
        '不能。',
        'My puppy hides.',
        '我不知道 heavy 是什么意思。',
        '用中文再说一次？',
      ]) {
        expect(reviewReadingTranscript(line), isFalse, reason: line);
      }
    },
  );
  const page = 'This dog is heavy. I cannot lift it.';
  late String last;
  String turn(String answer) => last = quickReadingTurn(page, answer, last)!;
  setUp(() => last = openingLine(page)!);
  test('hint still accepts the answer and avoids ambiguous praise', () {
    expect(quickReadingTurn(page, 'Yes, but I cannot lift it', last), isNull);
    expect(turn('没听懂'), contains('yes or no'));
    expect(turn('不能'), contains("That's right"));
  });
  test('two misses lead to a model and a short readback', () {
    turn('Yes');
    expect(turn('Yes'), contains('No. I cannot lift it.'));
    expect(turn('给我提示'), contains('This dog is...'));
    expect(turn('heavy'), endsWith('This dog is heavy.'));
    expect(turn('This dog is heavy'), contains('got the sentence'));
  });
  test('example, prediction, readback without network', () {
    turn('No');
    turn('What does heavy mean?');
    turn('My school bag very heavy');
    expect(quickReadingTurn(page, 'I do not have books', last), isNull);
    expect(turn('It has six big books inside.'), contains('Six big books!'));
    expect(turn('lighter'), endsWith('This dog is heavy.'));
    expect(turn('This dog is heavy.'), isNot(contains('?')));
  });
  test('affirmative action has opposite polarity', () {
    const other = 'This box is light. I can lift it.';
    final hint = quickReadingTurn(other, 'No', openingLine(other)!)!;
    expect(quickReadingTurn(other, 'Yes', hint), contains("That's right"));
  });

  test('use clues for a different object and return after a second hint', () {
    turn('My basket very heavy');
    expect(turn('给我提示'), contains('inside'));
    expect(turn('three apples'), startsWith('Three apples!'));
    expect(turn('heavier'), contains('empty'));
    expect(turn('yes'), endsWith('This dog is heavy.'));
  });
  test('word questions do not get mistaken for an answer', () {
    expect(quickReadingTurn(page, 'What does curious mean?', last), isNull);
  });
  test('a generic read-along accepts a partial line then a full line', () {
    const story = 'We go to the park.';
    final cue = quickReadingTurn(story, '没听懂', openingLine(story)!)!;
    final model = quickReadingTurn(story, 'the park', cue)!;
    expect(model, endsWith(story));
    expect(quickReadingTurn(story, story, model), contains('got the sentence'));
  });
}
