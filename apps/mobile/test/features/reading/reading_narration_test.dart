import 'package:common_learn_english/features/reading/data/reading_continuous_tts.dart';
import 'package:common_learn_english/features/reading/data/reading_narration.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final String fault in [
    'first',
    'prefetch',
    'decode',
    'stop',
    'normal',
  ]) {
    test('narration across pages: $fault', () async {
      final ReadingNarration session = ReadingNarration();
      final List<String> heard = [];
      int switches = 0;
      bool active = true;
      for (final String page in ['One. Two.', 'Three.']) {
        await session.page(
          units: splitReadingSpeakUnits(page),
          active: () => active,
          resolve: (ReadingSpeakUnit u) async {
            if (fault == 'first' || (fault == 'prefetch' && u.text == 'Two.')) {
              throw StateError('502');
            }
            return u.text;
          },
          play: (String url, ReadingSpeakUnit u) async {
            await Future<void>.delayed(Duration.zero);
            if (fault == 'decode' && url == 'Two.')
              throw StateError('bad media');
            heard.add(url);
            if (fault == 'stop') active = false;
          },
          synthesize: (ReadingSpeakUnit u) async {
            switches++;
            return 'same voice ${u.text}';
          },
          onUnit: (_) {},
        );
      }
      expect(heard, switch (fault) {
        'stop' => ['One.'],
        'normal' => ['One.', 'Two.', 'Three.'],
        'first' => ['same voice One.', 'same voice Two.', 'same voice Three.'],
        _ => ['One.', 'same voice Two.', 'Three.'],
      });
      expect(switches, switch (fault) {
        'first' => 3,
        'decode' || 'prefetch' => 1,
        _ => 0,
      });
    });
  }
}
