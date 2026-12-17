import 'dart:io';
import 'package:common_learn_english/features/daily_review/domain/daily_review.dart';
import 'package:common_learn_english/features/word_guard/domain/study_run.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fsrs/fsrs.dart' as fsrs;
import 'package:hive_ce/hive.dart';

void main() {
  final now = DateTime(2026, 12, 17, 11);
  test(
    'study tickets survive restart, isolated by account, one per completion',
    () async {
      final dir = await Directory.systemTemp.createTemp();
      Hive.init(dir.path);
      addTearDown(() async {
        await Hive.close();
        await dir.delete(recursive: true);
      });
      await Hive.openBox<String>('prefs');
      final a = StudyRuns('a');
      expect(await a.grant('grammar', ['lesson'], now), true);
      expect(await a.grant('grammar', ['lesson'], now), false);
      expect(await a.grant('new', [], now), false);
      expect(await a.grant('new', ['cat', 'dog'], now), true);
      expect(await a.grant('new', ['dog', 'cat'], now), false);
      await Hive.close();
      await Hive.openBox<String>('prefs');
      expect(StudyRuns('b').remaining, 0);
      expect(a.remaining, 2);
      expect(await Future.wait([a.spend(), a.spend(), a.spend()]), [
        true,
        true,
        false,
      ]);
      await a.refund();
      expect(a.remaining, 1);
    },
  );
  test('today includes review and new words, not old, phrases or unseen', () {
    final yesterday = now.subtract(const Duration(days: 1));
    final sources = [
      for (final k in ['old', 'fresh', 'review', 'phrase', 'unseen'])
        ReviewSource(
          key: k,
          kind: k == 'phrase' ? ReviewKind.phrase : ReviewKind.word,
          question: k,
          answer: '释义',
          english: '',
          chinese: '',
          sourceLabel: '',
        ),
    ];
    final records = {
      for (final s in sources)
        if (s.key != 'unseen')
          s.key: ReviewRecord(
            key: s.key,
            order: 0,
            addedAt: yesterday,
            firstLearnedAt: s.key == 'fresh' ? now : yesterday,
            card: fsrs.Card(
              cardId: 1,
              lastReview: (s.key == 'old' ? yesterday : now).toUtc(),
            ),
          ),
    };
    expect(runWords(sources, records, now).map((p) => p.first), [
      'fresh',
      'review',
    ]);
  });
}
