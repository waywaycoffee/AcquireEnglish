import 'dart:math';

import 'word_guard_models.dart';

/// Sample before limiting the pool. Keep the strongest evidence per lemma.
List<WordGuardCard> forestDeck({
  required Iterable<WordGuardCard> due,
  required Iterable<WordGuardCard> missed,
  required Iterable<WordGuardCard> recent,
  required Iterable<WordGuardCard> book,
  required Random rng,
}) {
  final result = <String, WordGuardCard>{};
  void take(Iterable<WordGuardCard> cards, int count) {
    for (final c in cards) {
      if (count <= 0 || result.length >= 240) break;
      final key = c.lemma.trim().toLowerCase();
      if (key.isEmpty ||
          key.length > 32 ||
          c.gloss.trim().isEmpty ||
          result.containsKey(key))
        continue;
      result[key] = c;
      count--;
    }
  }

  final randomBook = book.toList()..shuffle(rng);
  take(due, 3);
  take(missed, 2);
  take(recent, 1);
  take(missed, 12);
  take(recent, 24);
  take(due, 48);
  take(randomBook, 240);
  take([...recent, ...due, ...missed], 240);
  if (result.length < 6) {
    take([
      for (final entry in const {
        'forest': '森林',
        'candy': '糖果',
        'shield': '护盾',
        'brave': '勇敢的',
        'whisper': '低语',
        'leaf': '树叶',
        'rain': '雨',
        'frost': '霜',
      }.entries)
        WordGuardCard(lemma: entry.key, gloss: entry.value, source: '森林'),
    ], 6 - result.length);
  }
  return result.values.toList();
}

/// Words that walk onto the field: today's new words, today's saves, then due.
/// Later lists do not replace a lemma already taken. Nothing else is added.
List<WordGuardCard> assembleTodayBattle({
  required Iterable<WordGuardCard> due,
  required Iterable<WordGuardCard> toLearn,
  required Iterable<WordGuardCard> collectedToday,
  int limit = 20,
}) {
  final Map<String, WordGuardCard> result = <String, WordGuardCard>{};
  void take(Iterable<WordGuardCard> cards) {
    for (final WordGuardCard card in cards) {
      if (result.length >= limit) return;
      final String key = card.lemma.trim().toLowerCase();
      if (key.isEmpty || card.gloss.trim().isEmpty || result.containsKey(key)) {
        continue;
      }
      result[key] = card;
    }
  }

  take(toLearn);
  take(collectedToday);
  take(due);
  return result.values.toList(growable: false);
}

List<WordGuardCard> forestMisses(Iterable<WordGuardCard> cards) =>
    <String, WordGuardCard>{
      for (final c in cards) c.lemma.trim().toLowerCase(): c,
    }.values.toList();
