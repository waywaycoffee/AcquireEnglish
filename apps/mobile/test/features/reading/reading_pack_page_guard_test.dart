import 'package:common_learn_english/features/reading/data/reading_continuous_tts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('readingPackUrlsInPage', () {
    test('keeps only pack rows that really appear on the page', () {
      const String page =
          'Dorothy lived in the midst of the great Kansas prairies. '
          'Uncle Henry was a farmer.';
      final Map<String, String> packUrls = <String, String>{
        'Dorothy lived in the midst of the great Kansas prairies.':
            'https://cdn/ok-1.mp3',
        // Server pagination put this sentence on another page.
        'Toto jumped out of Dorothy\u2019s arms and hid under the bed.':
            'https://cdn/other-page.mp3',
      };

      final Map<String, String> kept = readingPackUrlsInPage(page, packUrls);

      expect(kept.keys, <String>[
        'Dorothy lived in the midst of the great Kansas prairies.',
      ]);
      expect(kept.values.single, 'https://cdn/ok-1.mp3');
    });

    test('tolerates whitespace differences between pack and page', () {
      const String page = 'She was thin and gaunt,\nand never  smiled now.';
      final Map<String, String> packUrls = <String, String>{
        'She was thin and gaunt, and never smiled now.':
            'https://cdn/line.mp3',
      };

      expect(readingPackUrlsInPage(page, packUrls), packUrls);
    });

    test('returns empty when nothing matches, so playback falls back to TTS', () {
      const String page = 'Chapter II The Council with the Munchkins.';
      final Map<String, String> packUrls = <String, String>{
        'I The Cyclone Dorothy lived in the midst of the great prairies.':
            'https://cdn/wrong-page.mp3',
      };

      expect(readingPackUrlsInPage(page, packUrls), isEmpty);
    });
  });

  group('readingPackCoversUnits', () {
    test('mismatched pack does not count as ready', () {
      const String page = 'Aunt Em had a big bed in one corner.';
      final List<ReadingSpeakUnit> units = splitReadingSpeakUnits(page);
      final Map<String, String> packUrls = <String, String>{
        'Toto jumped out of Dorothy\u2019s arms.': 'https://cdn/x.mp3',
      };

      expect(readingPackCoversUnits(units, packUrls), isFalse);
    });

    test('fully matched page counts as ready', () {
      const String page = 'Aunt Em had a big bed in one corner.';
      final List<ReadingSpeakUnit> units = splitReadingSpeakUnits(page);
      final Map<String, String> packUrls = <String, String>{
        'Aunt Em had a big bed in one corner.': 'https://cdn/ok.mp3',
      };

      expect(readingPackCoversUnits(units, packUrls), isTrue);
    });
  });
}