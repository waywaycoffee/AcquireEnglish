import 'package:flutter/material.dart';

import '../../../words/domain/scene_memory_rules.dart';
import '../../../words/presentation/word_book_provider.dart';

/// Vocabulary mark layered under karaoke current-word highlight.
enum SubtitleVocabMark { none, key, saved, learned }

/// Favorites take precedence over personalized recommendations.
class SubtitleVocabularyHighlight {
  const SubtitleVocabularyHighlight._();

  /// Only favorited **single words** still in the active 生词 queue get tint.
  /// 「我已学会」(archived / known) never highlight again.
  /// Phrase / pattern cards must not paint every token in the sentence.
  static Set<String> savedWordsFromBook(List<WordEntry> entries) {
    return entries
        .where(shouldHighlightSceneFavorite)
        .map((WordEntry entry) => normalizeWord(entry.word))
        .where((String word) => word.length >= 2 && !word.contains(' '))
        .toSet();
  }

  /// Episode glossary stays on 词卡; never auto-paint every glossary key.
  static Set<String> keyWordsFromGlossary(Map<String, String> glossary) {
    return const <String>{};
  }

  static String normalizeToken(String raw) => normalizeWord(raw);

  static SubtitleVocabMark resolve({
    required String rawToken,
    required Set<String> savedWords,
    Set<String> learnedWords = const <String>{},
    required Set<String> keyWords,
  }) {
    final String word = normalizeToken(rawToken);
    if (word.isEmpty) {
      return SubtitleVocabMark.none;
    }
    // Active favorited 生词 always win — yellow highlight in every scene.
    if (savedWords.contains(word)) {
      return SubtitleVocabMark.saved;
    }
    // 「我已学会」/ reviewed-out lemmas: stop highlighting forever (no green tint).
    if (learnedWords.contains(word)) {
      return SubtitleVocabMark.none;
    }
    if (keyWords.contains(word)) {
      return SubtitleVocabMark.key;
    }
    return SubtitleVocabMark.none;
  }

  /// Vocabulary colors stay visible behind the subtitle text.
  static Color fill(
    SubtitleVocabMark mark, {
    required bool onDarkVideo,
  }) {
    return switch (mark) {
      SubtitleVocabMark.learned => onDarkVideo
          ? const Color(0xFF123E2C)
          : const Color(0xFFD5F4E0),
      SubtitleVocabMark.saved => onDarkVideo
          ? const Color(0xFF624A10)
          : const Color(0xFFFFEDAB),
      SubtitleVocabMark.key => onDarkVideo
          ? const Color(0xFF193D6E)
          : const Color(0xFFDDEBFF),
      SubtitleVocabMark.none => Colors.transparent,
    };
  }

  static Color border(
    SubtitleVocabMark mark, {
    required bool onDarkVideo,
  }) {
    return Colors.transparent;
  }

  /// Use a contrasting ink color on both subtitle surfaces.
  static Color textColor(
    SubtitleVocabMark mark, {
    required Color fallback,
    required bool onDarkVideo,
  }) {
    switch (mark) {
      case SubtitleVocabMark.learned:
        return onDarkVideo ? const Color(0xFF9AE6B4) : const Color(0xFF146638);
      case SubtitleVocabMark.saved:
        return onDarkVideo
            ? const Color(0xFFFFDB72)
            : const Color(0xFF765300);
      case SubtitleVocabMark.key:
        return onDarkVideo
            ? const Color(0xFFACD1FF)
            : const Color(0xFF174B9B);
      case SubtitleVocabMark.none:
        return fallback;
    }
  }

  static FontWeight fontWeight(
    SubtitleVocabMark mark, {
    required bool karaoke,
    required bool activeLine,
  }) {
    if (karaoke || mark == SubtitleVocabMark.saved || mark == SubtitleVocabMark.learned) {
      return FontWeight.w800;
    }
    if (mark == SubtitleVocabMark.key) {
      return FontWeight.w700;
    }
    return activeLine ? FontWeight.w700 : FontWeight.w600;
  }
}
