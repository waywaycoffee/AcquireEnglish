import 'package:common_learn_english/features/reading/data/reading_continuous_tts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('readingCachedSpeechPath', () {
    test('matches ECS content-addressed hash for a real Oz sentence', () {
      // Copied from ECS media/reading/packs/se-l-frank-baum/.../page-0.json.
      const String text =
          'I The Cyclone Dorothy lived in the midst of the great Kansas '
          'prairies, with Uncle Henry, who was a farmer, and Aunt Em, who was '
          'the farmer\u2019s wife.';

      final String? path = readingCachedSpeechPath(
        text,
        voice: 'longanfengyue',
      );

      expect(
        path,
        '/media/reading/tts/longanfengyue/'
        '76c814ab22c06958a55a992b157b80dfbe20485a.mp3',
      );
    });

    test('collapses whitespace and lowercases the voice', () {
      const String text = 'The house  was\nsmall.';
      final String? path = readingCachedSpeechPath(text, voice: ' LongZe_V3.1 ');

      expect(path, isNotNull);
      expect(path, contains('/media/reading/tts/longze_v3-1/'));
      expect(
        path,
        readingCachedSpeechPath('The house was small.', voice: 'longze_v3.1'),
      );
    });

    test('returns null on empty text', () {
      expect(readingCachedSpeechPath('   ', voice: 'longanfengyue'), isNull);
    });
  });

  group('readingVoiceSegment', () {
    test('folds unsafe characters like ECS voice_segment', () {
      expect(readingVoiceSegment('LongZe_V3.1'), 'longze_v3-1');
      expect(readingVoiceSegment('  '), 'default');
      expect(readingVoiceSegment('longanfengyue'), 'longanfengyue');
    });
  });
}