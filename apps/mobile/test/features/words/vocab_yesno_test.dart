import 'package:common_learn_english/features/words/domain/vocab_yesno.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('false alarms deflate estimate', () {
    final List<VocabYesNoItem> items = <VocabYesNoItem>[
      for (int i = 0; i < 10; i++)
        VocabYesNoItem(
          word: 'real$i',
          isReal: true,
          rank: 100 + i,
          layer: '0-1000',
        ),
      for (int i = 0; i < 10; i++)
        VocabYesNoItem(
          word: 'rare$i',
          isReal: true,
          rank: 15000 + i,
          layer: '10001-20000',
        ),
      for (int i = 0; i < 10; i++)
        VocabYesNoItem(word: 'pseudo$i', isReal: false),
    ];
    final Map<String, String> answers = <String, String>{
      for (int i = 0; i < 10; i++) 'real$i': 'yes',
      for (int i = 0; i < 10; i++) 'rare$i': 'no',
      for (int i = 0; i < 10; i++) 'pseudo$i': i < 2 ? 'yes' : 'no',
    };
    final VocabYesNoResult scored = scoreVocabYesNo(
      items: items,
      answers: answers,
    );
    expect(scored.pf, closeTo(0.2, 1e-6));
    expect(scored.estimate, lessThan(5000));
    expect(scored.reliability, 'medium');
    expect(scored.ciLow, lessThanOrEqualTo(scored.estimate));
    expect(scored.ciHigh, greaterThanOrEqualTo(scored.estimate));
  });

  test('fusion pulls a single high outlier toward prior', () {
    final VocabYesNoFusedEstimate fused = fuseVocabYesNoHistory(
      const <VocabYesNoHistoryEntry>[
        VocabYesNoHistoryEntry(
          estimate: 16000,
          ciLow: 12000,
          ciHigh: 20000,
          pf: 0.05,
          reliability: 'high',
          nReal: 20,
        ),
      ],
    );
    expect(fused.sampleCount, 1);
    expect(fused.estimate, lessThan(10000));
    expect(fused.estimate, greaterThan(2500));
  });

  test('second lower retest pulls fused estimate down', () {
    final VocabYesNoFusedEstimate fused = fuseVocabYesNoHistory(
      const <VocabYesNoHistoryEntry>[
        VocabYesNoHistoryEntry(
          estimate: 16000,
          ciLow: 12000,
          ciHigh: 20000,
          pf: 0.05,
          reliability: 'high',
          nReal: 20,
        ),
        VocabYesNoHistoryEntry(
          estimate: 4500,
          ciLow: 3200,
          ciHigh: 5800,
          pf: 0.0,
          reliability: 'high',
          nReal: 50,
        ),
      ],
    );
    expect(fused.sampleCount, 2);
    expect(fused.estimate, lessThan(9000));
    expect(fused.estimate, greaterThan(3500));
  });

  test('standard counts are 50 real + 25 pseudo', () {
    expect(vocabYesNoCounts('standard'), (nReal: 50, nPseudo: 25));
    expect(vocabYesNoCounts('quick'), (nReal: 20, nPseudo: 10));
  });

  test('all guessing yields zero', () {
    final List<VocabYesNoItem> items = <VocabYesNoItem>[
      const VocabYesNoItem(
        word: 'a',
        isReal: true,
        rank: 50,
        layer: '0-1000',
      ),
      const VocabYesNoItem(
        word: 'b',
        isReal: true,
        rank: 1500,
        layer: '1001-3000',
      ),
      const VocabYesNoItem(word: 'p1', isReal: false),
      const VocabYesNoItem(word: 'p2', isReal: false),
    ];
    final VocabYesNoResult scored = scoreVocabYesNo(
      items: items,
      answers: const <String, String>{
        'a': 'yes',
        'b': 'yes',
        'p1': 'yes',
        'p2': 'yes',
      },
    );
    expect(scored.estimate, 0);
    expect(scored.pTrue, 0);
    expect(scored.reliability, 'low');
  });
}
