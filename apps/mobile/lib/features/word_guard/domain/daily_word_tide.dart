import 'dart:convert';

import '../../daily_review/domain/daily_review.dart';
import 'word_guard_models.dart';
import 'word_guard_stages.dart';

const tideStage = WordGuardStage(
  id: 0,
  zoneId: 1,
  indexInZone: 3,
  waveCount: 3,
  enemyPool: ['slime'],
  firstClearCandy: 0,
  firstClearBoxes: 0,
  bossName: '词潮守卫',
);

class DailyWordTide {
  DailyWordTide(this.day, this.cards, this.claimed);

  final String day;
  final List<WordGuardCard> cards;
  final bool claimed;

  static DailyWordTide? create(
    DateTime now,
    Iterable<ReviewSource> sources,
    DailyReviewState state,
    Set<String> missed, {
    Set<String> learned = const <String>{},
  }) {
    final groups = List.generate(3, (_) => <ReviewSource>[]);
    for (final source in sources) {
      final record = state.records[source.key];
      if (source.kind != ReviewKind.word ||
          record == null ||
          source.question.trim().isEmpty ||
          source.answer.trim().isEmpty)
        continue;
      if (!record.isNew && !record.card.due.isAfter(now)) {
        groups[0].add(source);
      } else if (missed.contains(source.key) || record.lapses > 0) {
        groups[1].add(source);
      } else if (!record.isNew || learned.contains(source.key)) {
        groups[2].add(source);
      }
    }
    groups.first.sort(
      (left, right) => state.records[left.key]!.card.due.compareTo(
        state.records[right.key]!.card.due,
      ),
    );
    final seen = <String>{};
    final cards = <WordGuardCard>[];
    for (final source in groups.expand((group) => group)) {
      final word = source.question.trim();
      if (!seen.add(word.toLowerCase())) continue;
      cards.add(
        WordGuardCard(
          lemma: word,
          gloss: source.answer.trim(),
          reviewKey: source.key,
          audioUrl: source.audioUrl,
        ),
      );
      if (cards.length == 15) break;
    }
    return cards.length < 10
        ? null
        : DailyWordTide(reviewDayKey(now), cards, false);
  }

  DailyWordTide finish(bool cleared) =>
      DailyWordTide(day, cards, claimed || cleared);

  String encode() => jsonEncode({
    'day': day,
    'claimed': claimed,
    'cards': [
      for (final card in cards)
        {
          'key': card.reviewKey,
          'word': card.lemma,
          'gloss': card.gloss,
          'audio': card.audioUrl,
        },
    ],
  });

  factory DailyWordTide.decode(String raw) {
    final data = jsonDecode(raw) as Map<String, dynamic>;
    return DailyWordTide(data['day'] as String, [
      for (final row in data['cards'] as List)
        WordGuardCard(
          lemma: row['word'] as String,
          gloss: row['gloss'] as String,
          reviewKey: row['key'] as String,
          audioUrl: row['audio'] as String,
        ),
    ], data['claimed'] as bool);
  }
}

class TideAnswers {
  final results = <String, bool>{};
  void record(WordGuardCard card, bool correct) {
    if (card.reviewKey.isEmpty) return;
    results.update(
      card.reviewKey,
      (previous) => previous && correct,
      ifAbsent: () => correct,
    );
  }
}
