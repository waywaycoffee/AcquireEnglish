import 'package:common_learn_english/features/reading/domain/companion_repetition.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a missing page cannot become another visual task for the learner', () {
    expect(
      asksForUnavailablePage(
        "I can't see the page, so I don't know what comes next. Can you describe the picture to me?",
      ),
      isTrue,
    );
    expect(
      asksForUnavailablePage(
        "I don't have the page in front of me. What else do you see on it?",
      ),
      isTrue,
    );
    expect(
      asksForUnavailablePage('I can see the dog. Where is the ball?'),
      isFalse,
    );
    expect(asksForUnavailablePage("I can't see the moon. Can you?"), isFalse);
    expect(asksForUnavailablePage("I can't see the picture."), isFalse);
  });

  test('only close on a request for the next page or the end', () {
    for (final line in [
      'A clown face. What comes next?',
      'What happens next',
      'Is there a next page?',
      'Next page, please.',
      '翻到下一页。',
      '故事读完了吗？',
    ]) {
      expect(asksBeyondStory(line), isTrue, reason: line);
    }
    for (final line in [
      'I do not know what comes next.',
      'We can draw on the next page.',
      'What does next mean?',
      'Can we read that again?',
      'What comes next in the alphabet?',
      'I like the ending.',
    ]) {
      expect(asksBeyondStory(line), isFalse, reason: line);
    }
  });

  test('same reaction with a new phrasing is still one question', () {
    String? check(String line, {String child = 'Yes!'}) =>
        companionQuestionExit(
          reply: line,
          previousTeacherLines: [
            'Did it make you laugh when the clown fell down?',
          ],
          child: child,
          freeChat: true,
        );
    const again = 'Nice try. Does the clown falling over make you laugh?';
    expect(check(again), isNotNull);
    expect(check('Did you laugh when the clown fell?'), isNotNull);
    expect(check('Did you laugh when the dog fell?'), isNull);
    expect(check('Why did you laugh when the clown fell?'), isNull);
    expect(check('Did you cry when the clown fell?'), isNull);
    expect(check(again, child: 'Please repeat.'), isNull);
  });

  test(
    'a fifth unrelated request cannot restart a stalled page through hints',
    () {
      for (final child in ["I don't know.", 'Next question.', 'Yes.']) {
        expect(
          companionQuestionExit(
            reply: 'Can you tell me about your pet?',
            previousTeacherLines: [
              'Tell me about the show.',
              'What do you see?',
              'Where are they?',
              'Did you laugh?',
            ],
            child: child,
            freeChat: true,
          ),
          isNotNull,
        );
      }
    },
  );

  test(
    'free chat remembers a prediction across long tangents and yields the floor',
    () {
      const String question = 'What do you think she does next?';
      final earlier = <String>[
        'One more thing. $question',
        ...List.filled(12, 'You chose the path home.'),
      ];
      String? check(String reply, String child, List<String> recent) =>
          companionQuestionExit(
            reply: reply,
            previousTeacherLines: recent,
            child: child,
            freeChat: true,
          );
      expect(
        check('Back to the story. $question', 'She goes home.', earlier),
        contains('pause'),
      );
      expect(check(question, 'Can you say that again?', earlier), isNull);
      const four = [
        'What color?',
        'How big?',
        'What happens next?',
        'What else?',
      ];
      expect(
        check('She walks home. Does she sing?', 'She walks.', four),
        'She walks home.',
      );
      expect(check('She walks home.', 'What about her?', four), isNull);
    },
  );

  const String ask = 'What color is the boat?';
  const String hint = 'Look again. $ask';
  const String model = 'The boat is yellow.';
  String? stop(
    String reply, {
    List<String> prior = const <String>[ask, hint],
    String child = 'Blue.',
    String? example = model,
  }) => companionQuestionExit(
    reply: reply,
    previousTeacherLines: prior,
    child: child,
    example: example,
  );

  test(
    'allow a helpful second try but cap a third version of the same task',
    () {
      expect(stop(hint, prior: const <String>[ask]), isNull);
      final String? exit = stop(
        'Good try! Can you tell me the colour of the boat?',
      );
      expect(exit, contains(model));
      expect(exit, isNot(contains('?')));
      expect(exit, isNot(contains('Blue')));
      expect(stop('Great, what’s the color of that boat?'), isNull);
      expect(stop('Look, what’s the color of the boat?'), isNotNull);
      expect(stop('Which color can you see on the boat?'), isNotNull);
      expect(stop('Can you tell me what color the boat is?'), isNotNull);
    },
  );

  test('spot repeated questions across asides and different praise', () {
    const List<String> turns = <String>[
      'Nice! What can you see in the picture?',
      'Those are your favorite animals!',
      'Tell me, what do you notice in the picture?',
      'You can say, “My dog is called Max.”',
    ];
    expect(stop('What do you spot in the picture?', prior: turns), isNotNull);
    expect(stop('What else do you see in the picture?', prior: turns), isNull);
    expect(stop('What do you see at school?', prior: turns), isNull);
    expect(stop('Who do you see in the picture?', prior: turns), isNull);
    expect(
      stop(
        ask,
        prior: <String>[ask, hint, ...List<String>.filled(8, 'Look here.')],
      ),
      isNull,
    );
    expect(
      stop(
        'Which part did you like best?',
        prior: const <String>[
          'What is your favorite part of this story?',
          'What part of the book did you like the best?',
        ],
      ),
      isNotNull,
    );
  });

  test('keep names, reference targets, task identifiers and cloze content', () {
    for (final (String, String) pair in <(String, String)>[
      (ask, 'What color is the bus?'),
      (ask, 'What color is your boat?'),
      (ask, 'What shape is the boat?'),
      ('Is it blue or yellow?', 'Is it blue or red?'),
      ('Is it blue, green or red?', 'Is it pink, green or red?'),
      ('Can you say “blue”, please?', 'Can you say “green”, please?'),
      ('Look on the left. What is this?', 'Look on the right. What is this?'),
      (
        'Can you make a sentence with “dog”?',
        'Can you make a sentence with “cat”?',
      ),
      ('What does Max like to do?', 'What does Liz like to do?'),
      (
        'Which word fits here? “I can ___.”',
        'Which word fits here? “I see ___.”',
      ),
      (
        'Page 3, sentence 1. What do I see?',
        'Page 3, sentence 2. What do I see?',
      ),
      (
        'Page 2, sentence 1. What do I see?',
        'Page 3, sentence 1. What do I see?',
      ),
      ('Who does the dog chase?', 'Who chases the dog?'),
      ('What can you do?', 'What can’t you do?'),
      (
        'Take your time. Say it with me. I see a dog.',
        'Say it with me. I see a cat.',
      ),
    ]) {
      final List<String> prior = <String>[pair.$1, pair.$1];
      expect(stop(pair.$2, prior: prior), isNull, reason: pair.toString());
      expect(stop(pair.$1, prior: prior), isNotNull, reason: pair.$1);
    }
  });

  test('even alternating short echo and confirmation prompts terminate', () {
    const String echo = 'Say it with me. I can swim.';
    const String check = 'Did you mean “I can swim.”? Let’s try together.';
    expect(
      stop(
        'Take your time. $echo',
        prior: const <String>[echo, check],
        example: 'I can swim.',
      ),
      contains('I can swim.'),
    );
    expect(
      stop(check, prior: const <String>[echo, check], example: 'I can swim.'),
      isNotNull,
    );
  });

  test('respect explicit replay requests and earlier requests to move on', () {
    for (final String child in <String>[
      'Again!',
      'Could you say that again?',
      'Can you repeat the question?',
      '请再说一遍',
      '再问一次',
    ]) {
      expect(stop(ask, child: child), isNull, reason: child);
    }
    expect(
      stop(
        ask,
        prior: const <String>[ask],
        child: 'You already asked me that.',
      ),
      isNotNull,
    );
    expect(stop(ask, prior: const <String>[ask], child: '不要一直问'), isNotNull);
    expect(stop('What happens next?', child: '换个问题'), isNull);
  });

  test('support Chinese, no question mark, and avoid invented answers', () {
    expect(
      stop('好呀，小船是什么颜色？', prior: const <String>['小船是什么颜色？', '再看看。小船是什么颜色？']),
      isNotNull,
    );
    expect(stop('Now, what color is the boat'), isNotNull);
    expect(stop('You can say, “The boat is yellow.”'), isNull);
    for (final String? example in <String?>[
      null,
      '',
      'Is the bus red?',
      'I see ___.',
      'A. red  B. blue',
      'Well. Ask me again.',
    ]) {
      final String? exit = stop(ask, example: example);
      expect(exit, isNotNull);
      expect(
        exit,
        isNot(
          contains(
            RegExp('[?？]|red|yellow|blue|___|again', caseSensitive: false),
          ),
        ),
      );
    }
  });
}
