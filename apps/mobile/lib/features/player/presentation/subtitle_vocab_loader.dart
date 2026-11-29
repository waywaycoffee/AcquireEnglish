import '../../reading/data/reading_gloss.dart';
import '../../words/data/offline_word_dictionary.dart';
import '../domain/subtitle_vocab_freq.dart';

/// Shared by 字幕词汇 (frame 05) and the PDF appendix (frame 06).
Future<List<SubtitleVocabEntry>> buildSubtitleVocabAsync({
  required ReadingFrequencyLexicon lexicon,
  required OfflineWordDictionary dictionary,
  required int threshold,
  required Iterable<String> englishLines,
}) async {
  try {
    await dictionary.ensureLoaded();
  } catch (_) {
    // Offline dictionary missing → still list words by frequency.
  }
  return buildSubtitleVocab(
    englishLines: englishLines,
    rankOf: lexicon.rankOf,
    glossOf: (String word) {
      final OfflineWordDefinition? def = dictionary.lookupSync(word);
      if (def == null) return '';
      return compactVocabGloss(def.translation);
    },
    threshold: threshold,
  );
}
