import 'dart:async';
import 'package:common_learn_english/features/shared/data/word_pronunciation_service.dart';
import 'package:common_learn_english/features/word_guard/presentation/game_speech.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('recording first, cache only on miss, no synthesis', () async {
    final List<String> requests = [];
    Future<String?> probe(String text, String voice) async {
      requests.add('$text/$voice');
      return null;
    }

    expect(
      await GameSpeech.recordedAudio('apple', 'https://test/clip', '', probe),
      'https://test/clip',
    );
    expect(requests, isEmpty);
    expect(await GameSpeech.recordedAudio('book', null, '', probe), isNull);
    expect(await GameSpeech.recordedAudio('书', null, 'voice1', probe), isNull);
    expect(requests, ['book/longanfengyue', '书/voice1']);
  });
  test(
    'reward pairs are ordered and quiz supersedes an unresolved clip',
    () async {
      final List<String> played = [];
      final Completer<String?> slow = Completer<String?>();
      final GameSpeech speech = GameSpeech(
        (String t) async => t == 'late' ? slow.future : 'url',
        () => fail('unexpected failure'),
        player: WordPronunciationService(
          speakOverride: (String s) async {
            played.add(s);
          },
        ),
      );
      unawaited(speech.reward('book', '书'));
      await speech.reward('pen', '笔');
      final Future<void> late = speech.reward('late', '迟');
      await Future<void>.delayed(Duration.zero);
      await speech.quiz('quiz');
      slow.complete('old');
      await late;
      expect(played, ['book', '书', 'pen', '笔', 'quiz']);
    },
  );
  test('cloud failure never requests synthesized fallback', () async {
    int warnings = 0;
    final GameSpeech speech = GameSpeech(
      (_) async => null,
      () {
        warnings++;
      },
      player: WordPronunciationService(
        speakOverride: (_) async => fail('unexpected playback'),
      ),
    );
    await speech.reward('book', '书');
    expect(warnings, 1);
    await expectLater(
      speech.quiz('book'),
      throwsA(isA<WordPronunciationException>()),
    );
  });
}
