import 'package:common_learn_english/features/daily_review/domain/syllabus_new_word_order.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const Map<String, int> tableOrder = <String, int>{
    'zebra': 0,
    'ability': 1,
    'middle': 2,
    'apple': 3,
  };

  test('table order follows SyllabusBook.words ingest index, not A→Z', () {
    final List<String> keys = <String>[
      'syllabus:gaokao_core:ability',
      'syllabus:gaokao_core:apple',
      'syllabus:gaokao_core:zebra',
      'syllabus:gaokao_core:middle',
    ];
    final List<String> ordered = orderBySyllabusTable<String>(
      items: keys,
      lemmaOf: (String k) => k.split(':').last,
      keyOf: (String k) => k,
      bookOrder: tableOrder,
    );
    expect(
      ordered.map((String k) => k.split(':').last).toList(),
      <String>['zebra', 'ability', 'middle', 'apple'],
    );
  });

  test('daily shuffle is stable for same book+day and differs across days', () {
    final List<String> lemmas = tableOrder.keys.toList()
      ..sort((String a, String b) => tableOrder[a]!.compareTo(tableOrder[b]!));
    final DateTime day = DateTime(2026, 5, 1);
    final Map<String, int> a = syllabusDailyShuffleRanks(
      tableLemmas: lemmas,
      bookId: 'gaokao_core',
      day: day,
    );
    final Map<String, int> b = syllabusDailyShuffleRanks(
      tableLemmas: lemmas,
      bookId: 'gaokao_core',
      day: day,
    );
    expect(a, b);

    final List<String> waiting = <String>['ability', 'apple', 'middle'];
    final List<String> pass1 = orderByDailyShuffle<String>(
      items: waiting,
      lemmaOf: (String w) => w,
      keyOf: (String w) => w,
      shuffleRanks: a,
    );
    final List<String> pass2 = orderByDailyShuffle<String>(
      items: List<String>.of(waiting),
      lemmaOf: (String w) => w,
      keyOf: (String w) => w,
      shuffleRanks: b,
    );
    expect(pass1, pass2);

    // Dropping a learned word keeps relative order of the rest.
    final List<String> afterLearn = orderByDailyShuffle<String>(
      items: waiting.where((String w) => w != pass1.first).toList(),
      lemmaOf: (String w) => w,
      keyOf: (String w) => w,
      shuffleRanks: a,
    );
    expect(afterLearn, pass1.skip(1).toList());

    final Map<String, int> nextDay = syllabusDailyShuffleRanks(
      tableLemmas: lemmas,
      bookId: 'gaokao_core',
      day: day.add(const Duration(days: 1)),
    );
    expect(nextDay, isNot(a));

    final int seedA = syllabusShuffleSeed(bookId: 'gaokao_core', day: day);
    final int seedB = syllabusShuffleSeed(bookId: 'cet4_core', day: day);
    expect(seedA, isNot(seedB));
  });
}
