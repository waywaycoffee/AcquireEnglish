import 'package:common_learn_english/features/player/domain/subtitle_vocab_freq.dart';
import 'package:common_learn_english/features/player/presentation/player_mock_state.dart';
import 'package:common_learn_english/features/player/presentation/subtitle_vocab_freq_screen.dart';
import 'package:common_learn_english/features/reading/data/reading_gloss.dart';
import 'package:common_learn_english/features/words/data/offline_word_dictionary.dart';
import 'package:common_learn_english/features/words/presentation/learner_level_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeDict extends OfflineWordDictionary {
  @override
  Future<void> ensureLoaded() async {}

  @override
  OfflineWordDefinition? lookupSync(String rawWord) => OfflineWordDefinition(
        translation: 'n. ${rawWord}义\\nvt. 其他',
        phonetic: 'x',
        partOfSpeech: '',
      );
}

const Map<String, int> _ranks = <String, int>{
  'on': 20,
  'night': 400,
  'storm': 4000,
  'hammer': 9000,
};

List<SubtitleVocabEntry> _build() => buildSubtitleVocab(
      englishLines: const <String>[
        'On this night, the storm hit.',
        'Storm and hammer; on and on.',
        "The storm's edge",
        'Zzxq nobody',
      ],
      rankOf: (String w) => _ranks[w],
      glossOf: (String w) => w == 'zzxq' ? '' : '$w释义',
      threshold: 3000,
    );

void main() {
  test('exam tag follows estimated frequency bands', () {
    expect(subtitleVocabExamTag(null), '');
    expect(subtitleVocabExamTag(100), 'CET4');
    expect(subtitleVocabExamTag(5000), 'CET6');
    expect(subtitleVocabExamTag(9000), 'IELTS');
    expect(subtitleVocabExamTag(15000), '');
  });

  test('生词 pinned first, folded possessives, noise dropped', () {
    final List<SubtitleVocabEntry> v = _build();
    expect(v.any((SubtitleVocabEntry e) => e.word == "storm's"), isFalse);
    final SubtitleVocabEntry storm =
        v.firstWhere((SubtitleVocabEntry e) => e.word == 'storm');
    expect(storm.count, 3);
    expect(storm.isNew, isTrue);
    expect(storm.examTag, 'CET4');
    // zzxq has neither rank nor gloss → dropped.
    expect(v.any((SubtitleVocabEntry e) => e.word == 'zzxq'), isFalse);
    // New words first; i+1 sweet spot (storm ~1.33x threshold) beats far hammer.
    final List<String> words = v.map((SubtitleVocabEntry e) => e.word).toList();
    expect(words.indexOf('storm'), lessThan(words.indexOf('hammer')));
    expect(words.indexOf('hammer'), lessThan(words.indexOf('on')));
    expect(words.indexOf('hammer'), lessThan(words.indexOf('night')));
  });

  test('filters and csv export', () {
    final List<SubtitleVocabEntry> v = _build();
    expect(
      filterSubtitleVocab(v, SubtitleVocabFilter.fresh)
          .every((SubtitleVocabEntry e) => e.isNew),
      isTrue,
    );
    expect(
      filterSubtitleVocab(v, SubtitleVocabFilter.highFreq)
          .map((SubtitleVocabEntry e) => e.word)
          .toSet(),
      <String>{'on', 'night'},
    );
    final String csv = exportSubtitleVocabCsv(v, title: 'T');
    expect(csv, contains('word,count,rank,exam,new,gloss'));
    expect(csv, contains('"storm",3,4000,CET4,1,"storm释义"'));
  });

  testWidgets('screen shows title, chips, rows and export CTA', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          readingFrequencyLexiconProvider.overrideWith(
            (Ref ref) async => ReadingFrequencyLexicon(_ranks),
          ),
          offlineWordDictionaryProvider.overrideWithValue(_FakeDict()),
          adaptiveReadingFreqThresholdProvider.overrideWithValue(3000),
        ],
        child: MaterialApp(
          theme: ThemeData(brightness: Brightness.dark),
          home: const SubtitleVocabFreqScreen(
            title: 't',
            lines: <PlayerSubtitleLine>[
              PlayerSubtitleLine(
                startTime: '0',
                english: 'The storm hit on the night. Storm again.',
                chinese: '',
                startMs: 0,
                endMs: 1000,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('字幕词汇'), findsOneWidget);
    expect(find.text('词频 · 考级 · 按水平置顶生词'), findsOneWidget);
    for (final String c in <String>['全部', '生词', '高频', 'CET4', 'CET6', 'IELTS']) {
      expect(find.text(c), findsWidgets);
    }
    expect(find.text('出现2次'), findsWidgets);
    expect(find.text('导出词汇'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('vocab-chip-fresh')));
    await tester.pumpAndSettle();
    expect(find.text('storm'), findsOneWidget);
    expect(find.text('night'), findsNothing);
  });
}
