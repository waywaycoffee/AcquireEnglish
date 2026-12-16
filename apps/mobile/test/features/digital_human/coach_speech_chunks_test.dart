import 'dart:async';

import 'package:common_learn_english/features/digital_human/domain/coach_speech_chunks.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const String opening = 'You noticed the little red boat!';
  const String question =
      'What do you think might happen to the boat when the wind starts blowing?';

  test(
    'a long turn has exactly two chunks with no punctuation or whitespace lost',
    () {
      const String first = '  Let’s look at the boat together.';
      const String rest = '\r\n  $question  It could be a fun adventure!  ';
      expect(coachSpeechChunks(first + rest), <String>[first, rest]);
      expect(coachSpeechChunks('$opening $question'), <String>[
        opening,
        ' $question',
      ]);
    },
  );

  test('Chinese and English may meet at a full-width sentence boundary', () {
    const String start = '刚才你找到了那只小船。';
    expect(coachSpeechChunks(start + question), <String>[start, question]);
    const String mixed = "Did you see where it's going?";
    const String rest = ' 仔细看看图里的小动物，为什么它一直朝着那边游呢？';
    expect(coachSpeechChunks(mixed + rest), <String>[mixed, rest]);
  });

  test(
    'silence, short prompts and unsuitable first boundaries are never padded',
    () {
      expect(coachSpeechChunks(''), isEmpty);
      expect(coachSpeechChunks(' \n\t'), isEmpty);
      for (final String text in <String>[
        '  Nice work!  ',
        'That sounds very exciting. Do you agree?',
        question,
        'Nice job! $opening $question',
        '$question Why?',
        '$opening What do you think will happen to the boat when',
        'When you look at the little red boat sailing away from the coast in this picture, what do you notice? $question',
        '刚才你找到了那只小船。仔细看看图里那些小动物，为什么它们一直朝着那边游呢？',
      ]) {
        expect(coachSpeechChunks(text), <String>[text], reason: text);
      }
    },
  );

  test('abbreviations, links, numbers and quoted passages stay intact', () {
    for (final String example in <String>[
      'The first person we met was Dr. Brown.',
      'I went to visit Ms. Chen.',
      'We can use a bright color, e.g. orange.',
      'Our friend came from the U.S.A.',
      'We spoke to James T. Miller.',
      'The little boat is 3.14 meters long.',
      'Please take a look at https://example.com/boats.',
      'Please take a look at school.example.org.',
      'The girl began reading 《A Little Red Boat》.',
      'She asked, “Can you see the boat?”',
      'She asked, "Can you see the boat?',
      "The story is called 'A Little Red Boat'.",
      'He spotted a boat (a red one!).',
      'Did you see the little boat?!',
      'The boat is going to...',
    ]) {
      final String text = '$example $question';
      expect(coachSpeechChunks(text), <String>[text], reason: text);
    }
  });

  test('models and read-back instructions stay together in either order', () {
    for (final String text in <String>[
      'Please repeat after me. $question',
      'Can we read together now? $question',
      '$opening Now read it aloud and try to match the rhythm you just heard.',
      '请听老师的示范然后跟读。$question',
      '$opening $opening $question',
    ]) {
      expect(coachSpeechChunks(text), <String>[text], reason: text);
    }
  });

  test(
    'play the first sentence while the tail is still being synthesized',
    () async {
      final List<String> events = <String>[];
      final Completer<bool> first = Completer<bool>();
      final Completer<String> second = Completer<String>();
      final Future<bool> result = playCoachSpeech(
        '$opening $question',
        splitReply: true,
        current: () => true,
        resolve: (String part) async {
          events.add('make $part');
          if (part == opening) return 'one';
          return second.future;
        },
        play: (String line, String audio, bool last) async {
          events.add('play $audio');
          if (!last) return first.future;
          return true;
        },
      );
      await Future<void>.delayed(Duration.zero);
      expect(events, <String>['make $opening', 'play one', 'make $question']);
      second.complete('two');
      await Future<void>.delayed(Duration.zero);
      expect(events, hasLength(3));
      first.complete(true);
      expect(await result, isTrue);
      expect(events.last, 'play two');
    },
  );

  test('a new turn discards both ready and failing continuations', () async {
    for (final bool fails in <bool>[false, true]) {
      bool current = true;
      final List<String> heard = <String>[];
      final Completer<bool> first = Completer<bool>();
      final Completer<String> second = Completer<String>();
      final Future<bool> result = playCoachSpeech(
        '$opening $question',
        splitReply: true,
        current: () => current,
        resolve: (String part) async {
          if (part == opening) return 'one';
          return second.future;
        },
        play: (String line, String audio, bool last) {
          heard.add(line);
          return first.future;
        },
      );
      await Future<void>.delayed(Duration.zero);
      current = false;
      first.complete(false);
      expect(await result, isFalse);
      if (fails) {
        second.completeError(StateError('late synthesis error'));
      } else {
        second.complete('two');
      }
      await Future<void>.delayed(Duration.zero);
      expect(heard, <String>[opening]);
    }
  });

  test(
    'manual replay stays intact, cancellation during synthesis is silent',
    () async {
      final List<String> clips = <String>[];
      const String whole = '$opening $question';
      expect(
        await playCoachSpeech(
          whole,
          splitReply: false,
          current: () => false,
          resolve: (String part) async {
            clips.add(part);
            return 'one';
          },
          play: (String line, String audio, bool last) =>
              fail('obsolete playback'),
        ),
        isFalse,
      );
      expect(clips, <String>[whole]);
    },
  );
}
