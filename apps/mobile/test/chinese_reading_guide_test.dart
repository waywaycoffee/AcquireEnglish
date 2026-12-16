import 'package:common_learn_english/features/reading/domain/companion_dialogue.dart';
import 'package:common_learn_english/features/reading/domain/reading_guide.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const String page = 'The bag is heavy. I cannot lift it.';

  test('Mandarin explanations keep the active page question', () {
    final ReadingGuide guide = ReadingGuide(page, chineseTeacher: true);
    final String opening = guide.opening!;
    expect(opening, contains('还是'));
    final String hint = guide.respond('heavy 是什么意思？', opening)!;
    expect(hint, contains('重的'));
    expect(hint, endsWith(opening));
    final String next = guide.respond('重', hint)!;
    expect(next, contains('你能提起'));
    final String inside = guide.respond('我的书包', next)!;
    expect(inside, endsWith('里面装了什么？'));
    expect(guide.respond('两本书', inside), contains('变轻'));
    expect(guide.respond('等一下', inside), '好，慢慢想，我等你。');
    expect(ReadingGuide(page).opening, startsWith('Which word'));
  });

  test('Chinese prompts keep English modelling and support turn changes', () {
    const String line = 'We like to play.';
    final ReadingGuide guide = ReadingGuide(line, chineseTeacher: true);
    expect(guide.opening, contains(line));
    final String clue = guide.giveNudge()!;
    expect(clue, contains('分开读'));
    final String model = guide.respond('请示范一下', clue)!;
    expect(model, contains(line));
    expect(model, contains('听我示范'));
    expect(guide.respond(line, model), contains('读完整了'));
    expect(guide.changeQuestion(), isNot(contains('Let’s')));
  });

  test('Mandarin gives a concrete grammar correction and model', () {
    final ReadingGuide guide = ReadingGuide(page, chineseTeacher: true);
    final String response = guide.respond('The bag heavy.', guide.opening!)!;
    expect(response, contains('形容词前要加 is'));
    expect(response, contains('The bag is heavy.'));
    final ReadingGuide place = ReadingGuide(
      'The cat is under the bed.',
      chineseTeacher: true,
    );
    expect(place.respond('在下面', place.opening!), contains('under'));
    expect(
      retryReadingHint('Where is he?', const <String>[], chineseTeacher: true),
      contains('地点'),
    );
  });

  test('Short-turn prompts identify the teacher and bound the message', () {
    final String prompt = companionTurnPrompt(
      '为什么' * 1000,
      previous: '啊' * 1000,
      chineseTeacher: true,
    );
    expect(prompt, startsWith('你是陪孩子共读的中教。'));
    expect(prompt, contains('解释知识点'));
    expect(prompt, isNot(contains('直接说一两句短英语')));
    expect(prompt.length, lessThanOrEqualTo(2000));
    expect(companionTurnPrompt('Hi!'), startsWith('你是陪孩子共读的外教。'));
  });
}
