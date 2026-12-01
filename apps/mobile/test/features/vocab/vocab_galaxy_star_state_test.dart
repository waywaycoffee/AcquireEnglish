import 'package:common_learn_english/features/daily_review/domain/daily_review.dart';
import 'package:common_learn_english/features/vocab/presentation/vocab_galaxy_layout.dart';
import 'package:common_learn_english/features/vocab/presentation/vocab_graph_tab.dart';
import 'package:common_learn_english/features/words/domain/syllabus_book.dart';
import 'package:common_learn_english/features/words/domain/vocab_entry.dart';
import 'package:common_learn_english/features/words/domain/word_review_settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fsrs/fsrs.dart' as fsrs;

ReviewRecord _record(String key) {
  return ReviewRecord(
    key: key,
    order: 1,
    addedAt: DateTime.utc(2024, 1, 1),
    card: fsrs.Card(cardId: 1),
  );
}

void main() {
  test('layoutVocabGalaxy caps huge exam books', () {
    final SyllabusBook book = SyllabusBook(
      id: 'gaokao_core',
      title: '高考核心',
      examTag: '高考',
      words: <SyllabusWord>[
        for (int i = 0; i < 4500; i++)
          SyllabusWord(
            word: 'word$i',
            gloss: '释义$i',
            cefr: 'B1',
            topic: i.isEven ? 'daily' : '',
          ),
      ],
    );

    final VocabGalaxyLayout layout = layoutVocabGalaxy(book);
    expect(layout.n, kVocabGalaxyMaxStars);
    expect(layout.stars, isNotEmpty);
    expect(layout.topics, isNotEmpty);
  });

  test('starStateForGalaxy stays O(keyed) with dense review maps', () {
    final DateTime now = DateTime.now();
    final Map<String, ReviewRecord> records = <String, ReviewRecord>{
      for (int i = 0; i < 4000; i++)
        'noise:$i': _record('noise:$i'),
      vocabFsrsKey('alpha', WordPracticeMode.recognize):
          _record(vocabFsrsKey('alpha', WordPracticeMode.recognize)),
      legacyWordFsrsKey('beta'): _record(legacyWordFsrsKey('beta')),
    };

    final Stopwatch sw = Stopwatch()..start();
    final List<int> states = <int>[
      for (int i = 0; i < 800; i++)
        starStateForGalaxy('word$i', records, now),
      starStateForGalaxy('alpha', records, now),
      starStateForGalaxy('beta', records, now),
    ];
    sw.stop();

    expect(states[800], 1); // alpha learning via keyed recognize
    expect(states[801], 1); // beta learning via legacy key
    expect(states.take(800).every((int s) => s == 0), isTrue);
    // Full-map scan per star would be millions of ops; keyed path stays quick.
    expect(sw.elapsedMilliseconds, lessThan(500));
  });
}
