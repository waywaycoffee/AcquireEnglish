import 'package:common_learn_english/features/words/domain/placement_mastery.dart';
import 'package:common_learn_english/features/words/domain/vocabulary_placement_adaptive.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  PlacementBandPool band({
    required int lo,
    required int hi,
    required List<(String, int)> words,
  }) {
    return PlacementBandPool(
      lo: lo,
      hi: hi,
      size: words.length,
      rawItems: <Map<String, dynamic>>[
        for (final (String w, int r) in words)
          <String, dynamic>{
            'word': w,
            'rank': r,
            'definition_cn': '$w def',
          },
      ],
    );
  }

  test('lights correct answers and safe-rank bank lemmas', () {
    final Set<String> known = placementLikelyKnownLemmas(
      estimate: 2000,
      knownFromTest: const <String>['realize'],
      missedFromTest: const <String>['obscure'],
      bands: <PlacementBandPool>[
        band(
          lo: 1,
          hi: 1000,
          words: const <(String, int)>[
            ('have', 25),
            ('coffee', 599),
            ('obscure', 900),
            ('stretch', 1800),
          ],
        ),
      ],
    );
    expect(known, containsAll(<String>['realize', 'have', 'coffee']));
    expect(known, isNot(contains('obscure')));
    expect(known, isNot(contains('stretch')));
  });

  test('missed answers extinguish even if below safe rank', () {
    final Set<String> known = placementLikelyKnownLemmas(
      estimate: 3000,
      knownFromTest: const <String>[],
      missedFromTest: const <String>['have'],
      bands: <PlacementBandPool>[
        band(
          lo: 1,
          hi: 100,
          words: const <(String, int)>[('have', 25), ('know', 30)],
        ),
      ],
    );
    expect(known, isNot(contains('have')));
    expect(known, contains('know'));
  });
}
