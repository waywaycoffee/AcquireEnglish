import 'package:flutter_test/flutter_test.dart';
import 'package:common_learn_english/features/reading/domain/reading_guide.dart';
import 'package:common_learn_english/features/reading/domain/companion_dialogue.dart';
import 'package:common_learn_english/features/shared/data/word_pronunciation_service.dart';

void main() {
  test(
    'illustrator and leveled reading metadata do not become spoken practice',
    () {
      expect(
        usablePageText(
          'A Book Illustrated by A. Author Correlation Reading Recovery 9-10',
        ),
        isFalse,
      );
      expect(usablePageText('A Book Fountas and Pinnell DRA 10'), isFalse);
      expect(usablePageText('How does a clown put on her face?'), isTrue);
    },
  );

  test(
    'a glossary gets a meaning question without a story prediction or garbled echo',
    () {
      final guide = ReadingGuide(
        'Glossary cultures (noun) the ideas and customs of different groups of people p. 7',
      );
      expect(guide.opening, contains('cultures'));
      expect(guide.opening, isNot(contains('next')));
      expect(guide.giveNudge(), isNull);
      expect(guide.respond('give me a hint', guide.opening!), isNull);
      expect(guide.changeQuestion(), isNot(contains('next')));
      expect(
        ReadingGuide('Glossary: word meanings.').opening,
        contains('word'),
      );
    },
  );

  test('a review example never starts a story or a prediction hint', () {
    const passage = 'driver\nThe bus driver waited while I found my ticket.';
    const prompt = 'Can you tell me something about yourself using “driver”?';
    final guide = ReadingGuide(passage, reviewPrompt: prompt);
    expect(guide.opening, prompt);
    expect(guide.giveNudge(), isNull);
    expect(guide.respond('again please', prompt), prompt);
    expect(guide.respond('give me a hint', prompt), isNull);
    expect(guide.changeQuestion(), isNot(contains('next')));
    expect(ReadingGuide(passage).opening, contains('happens next'));
  });

  const dog = 'This dog is light. I can lift it.';
  const actions = 'I read all by myself. I think all by myself.';
  test(
    'silent learner gets just one cue and can continue with the same question',
    () {
      final guide = ReadingGuide(actions);
      expect(guide.opening, contains('without help'));
      final clue = guide.giveNudge()!;
      expect(clue, contains('action'));
      expect(guide.giveNudge(), isNull);
      expect(guide.respond('again please', clue), clue);
      final follow = guide.respond('Think.', clue)!;
      expect(follow, contains('Think, yes!'));
      expect(
        guide.respond('I can to draw', follow),
        contains(
          'After “can”, say “draw”. You can draw by yourself! What do you like to draw?',
        ),
      );
    },
  );
  test(
    'check meaning before grammar, prompt repair, follow the student then return to the book',
    () {
      final guide = ReadingGuide(dog);
      var last = guide.opening!;
      String reply(String text) => last = guide.respond(text, last)!;
      expect(reply('The dog heavy'), contains('I can lift it'));
      expect(reply('the dog light'), contains('Add “is”. This dog is light.'));
      expect(reply('my school bag'), contains("What's inside it?"));
      expect(reply('six books'), startsWith('Six books!'));
      expect(reply('heavier'), contains('empty'));
      expect(reply('yes'), contains('Your turn: This dog is light.'));
    },
  );
  test(
    'scale help down through clue, either-or, model and productive retry',
    () {
      final guide = ReadingGuide(actions);
      var last = guide.opening!;
      String reply(String text) => last = guide.respond(text, last)!;
      expect(reply("I don't know"), contains('means without help'));
      expect(reply('我不会'), contains('sleep or read'));
      expect(reply('sleep'), contains('Listen first.'));
      expect(
        reply('I read all by myself.'),
        contains('What can you do by yourself?'),
      );
      expect(reply('给我提示'), contains('Try “I can'));
      expect(reply('sing'), contains('song'));
    },
  );
  test(
    'personal and ambiguous replies do not get marked against a stale question',
    () {
      final guide = ReadingGuide(dog);
      for (final value in [
        'The dog is not heavy.',
        'Light?',
        'I think it is neither.',
        'What happened?',
      ]) {
        expect(guide.respond(value, guide.opening!), isNull);
      }
      expect(guide.respond('light', 'What do you like to eat?'), isNull);
      expect(
        guide.respond('What does lift mean?', guide.opening!),
        contains('pick it up'),
      );
      expect(
        quickReadingTurn('The light is on.', 'What does light mean?', ''),
        isNull,
      );
    },
  );
  test(
    'repeated errors get one model, a correct retry earns a new question',
    () {
      final g = ReadingGuide('The crow was thirsty.');
      final clue = g.respond('hungry', g.opening!)!;
      expect(clue, contains('was'));
      final model = g.respond('hungry', clue)!;
      expect(model, contains('The crow was thirsty.'));
      expect(
        g.respond('The crow was thirsty.', model),
        contains('something else'),
      );
    },
  );
  test(
    'help is distinct from an attempt, and subject changes stay ungraded',
    () {
      for (final input in [
        'Repeat, please.',
        'Could you say that again?',
        '我不知道',
        '可以给个提示吗',
        '示范一下',
        'Show me how',
        '再读一遍',
      ]) {
        expect(asksForReadingHelp(input), isTrue, reason: input);
      }
      final guide = ReadingGuide(dog);
      expect(guide.respond('示范一下', guide.opening!), contains('Listen first.'));
      expect(guide.changeQuestion(), contains('What comes next?'));
      expect(guide.respond('light', 'A new question?'), isNull);
      expect(retryReadingHint('Where is it?', []), contains('place'));
      expect(
        retryReadingHint('Why?', ['water', 'tree', 'secret']),
        isNot(contains('secret')),
      );
      expect(
        teacherPlaybackGrace,
        lessThan(pronunciationEndGraceFor('Hello again!')),
      );
    },
  );
  test(
    'generic echo leads to a follow-up and incomplete pages stay open to tutor',
    () {
      final guide = ReadingGuide('We went to the park.');
      final hint = guide.respond('没听懂', guide.opening!)!;
      expect(hint, contains('What comes next?'));
      final model = guide.respond('the park', hint)!;
      expect(guide.respond('We went to the park.', model), contains('notice'));
      expect(ReadingGuide('Crow.').opening, isNull);
    },
  );

  test(
    'help stays on the current question, including a personal extension',
    () {
      final guide = ReadingGuide(dog);
      final follow = guide.respond('light', guide.opening!)!;
      final example = guide.respond('示范一下', follow)!;
      expect(example, contains('I can lift my bag.'));
      final inside = guide.respond('my bag', example)!;
      final hint = guide.respond('没听懂', inside)!;
      expect(hint, contains('one thing inside'));
      final model = guide.respond('示范一下', hint)!;
      expect(model, contains('two books'));
      expect(
        guide.respond('I have three pencils', model),
        contains('Three pencils!'),
      );
      expect(guide.respond('没听懂', 'Can you lift your schoolbag?'), isNull);
    },
  );

  test(
    'different subject, tentative answer and unrelated choices are not forced into a grade',
    () {
      final ambiguous = ReadingGuide(
        "This dog is light. That dog is heavy. I can't lift it.",
      );
      expect(ambiguous.opening, isNot(contains('heavy or light')));
      final guide = ReadingGuide('I read by myself. I think by myself.');
      expect(
        guide.respond("I’m not sure, but I think I read.", guide.opening!),
        isNull,
      );
      final clue = guide.respond('没听懂', guide.opening!)!;
      final choice = guide.respond('给我提示', clue)!;
      expect(guide.respond('think', choice), isNull);
      expect(guide.respond('I read by myself.', choice), contains('Read, yes'));
    },
  );

  test('a location answer grows into a new question about the learner', () {
    final guide = ReadingGuide('The cat is under the table.');
    expect(guide.opening, 'Where is the cat?');
    final hint = guide.respond('on the table', guide.opening!)!;
    final personal = guide.respond('under the table', hint)!;
    expect(personal, contains('favorite book'));
    expect(guide.respond('on my desk', personal), contains('On my desk!'));
  });
  test(
    'narrative asks for prediction without pretending to know a correct answer',
    () {
      final g = ReadingGuide(
        'A little turtle crawled very slowly toward the pond.',
      );
      expect(g.opening, contains('happens next'));
      expect(g.giveNudge(), contains('might'));
      expect(g.respond('It will swim.', g.opening!), isNull);
    },
  );
}
