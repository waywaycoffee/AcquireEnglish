import '../../words/domain/learner_level.dart';

/// Frame 05 — subtitle vocabulary with frequency, exam band and level-aware
/// 生词 ordering.
///
/// Exam bands are **estimated from the offline top-20k frequency rank** (no
/// official CET/IELTS lists ship in the APK). Cutoffs are intentionally coarse
/// and documented here so UI + PDF share one definition.
const int kSubtitleVocabHighFreqRank = 3000;
const int kSubtitleVocabCet4MaxRank = 4500;
const int kSubtitleVocabCet6MaxRank = 7000;
const int kSubtitleVocabIeltsMaxRank = 12000;

enum SubtitleVocabFilter { all, fresh, highFreq, cet4, cet6, ielts }

extension SubtitleVocabFilterLabel on SubtitleVocabFilter {
  String get label => switch (this) {
        SubtitleVocabFilter.all => '全部',
        SubtitleVocabFilter.fresh => '生词',
        SubtitleVocabFilter.highFreq => '高频',
        SubtitleVocabFilter.cet4 => 'CET4',
        SubtitleVocabFilter.cet6 => 'CET6',
        SubtitleVocabFilter.ielts => 'IELTS',
      };
}

/// Estimated exam band tag for a frequency [rank]; empty when beyond IELTS band.
String subtitleVocabExamTag(int? rank) {
  if (rank == null || rank <= 0) return '';
  if (rank <= kSubtitleVocabCet4MaxRank) return 'CET4';
  if (rank <= kSubtitleVocabCet6MaxRank) return 'CET6';
  if (rank <= kSubtitleVocabIeltsMaxRank) return 'IELTS';
  return '';
}

class SubtitleVocabEntry {
  const SubtitleVocabEntry({
    required this.word,
    required this.count,
    required this.rank,
    required this.gloss,
    required this.examTag,
    required this.isNew,
  });

  final String word;
  final int count;

  /// 1-based offline frequency rank; null when outside the top-20k list.
  final int? rank;
  final String gloss;
  final String examTag;

  /// True when the word sits beyond the learner's frequency frontier.
  final bool isNew;

  bool get isHighFreq => rank != null && rank! <= kSubtitleVocabHighFreqRank;
}

final RegExp _wordPattern = RegExp(r"[A-Za-z]+(?:['’][A-Za-z]+)?");

/// Count lowercase English tokens (possessive `'s` folded) across [texts].
Map<String, int> countSubtitleWords(Iterable<String> texts) {
  final Map<String, int> counts = <String, int>{};
  for (final String text in texts) {
    for (final RegExpMatch m in _wordPattern.allMatches(text)) {
      String w = m.group(0)!.toLowerCase().replaceAll('’', "'");
      if (w.endsWith("'s")) w = w.substring(0, w.length - 2);
      if (w.length < 2) continue;
      counts[w] = (counts[w] ?? 0) + 1;
    }
  }
  return counts;
}

/// Build the vocab list: 生词 pinned first (i+1 order for [threshold]), then
/// the rest by occurrence count.
///
/// Words with neither a frequency rank nor a gloss (names, ASR noise) are
/// dropped so they never flood 生词.
List<SubtitleVocabEntry> buildSubtitleVocab({
  required Iterable<String> englishLines,
  required int? Function(String word) rankOf,
  required String Function(String word) glossOf,
  required int threshold,
}) {
  final Map<String, int> counts = countSubtitleWords(englishLines);
  final List<SubtitleVocabEntry> entries = <SubtitleVocabEntry>[];
  for (final MapEntry<String, int> e in counts.entries) {
    final int? rank = rankOf(e.key);
    final String gloss = glossOf(e.key).trim();
    if (rank == null && gloss.isEmpty) continue;
    entries.add(
      SubtitleVocabEntry(
        word: e.key,
        count: e.value,
        rank: rank,
        gloss: gloss,
        examTag: subtitleVocabExamTag(rank),
        isNew: rank == null || rank > threshold,
      ),
    );
  }
  entries.sort((SubtitleVocabEntry a, SubtitleVocabEntry b) {
    if (a.isNew != b.isNew) return a.isNew ? -1 : 1;
    if (a.isNew) {
      final int byScore = iPlus1LearnScore(
        freqRank: b.rank,
        threshold: threshold,
      ).compareTo(iPlus1LearnScore(freqRank: a.rank, threshold: threshold));
      if (byScore != 0) return byScore;
    }
    final int byCount = b.count.compareTo(a.count);
    if (byCount != 0) return byCount;
    return a.word.compareTo(b.word);
  });
  return entries;
}

List<SubtitleVocabEntry> filterSubtitleVocab(
  List<SubtitleVocabEntry> entries,
  SubtitleVocabFilter filter,
) {
  bool keep(SubtitleVocabEntry e) => switch (filter) {
        SubtitleVocabFilter.all => true,
        SubtitleVocabFilter.fresh => e.isNew,
        SubtitleVocabFilter.highFreq => e.isHighFreq,
        SubtitleVocabFilter.cet4 => e.examTag == 'CET4',
        SubtitleVocabFilter.cet6 => e.examTag == 'CET6',
        SubtitleVocabFilter.ielts => e.examTag == 'IELTS',
      };
  return entries.where(keep).toList(growable: false);
}

/// Compact single-line gloss from an ECDICT translation blob.
String compactVocabGloss(String raw, {int maxChars = 48}) {
  String t = raw.replaceAll(r'\n', '；').replaceAll('\n', '；').trim();
  t = t.replaceAll(RegExp(r'\[[^\]]*\]\s*'), '');
  if (t.length > maxChars) t = '${t.substring(0, maxChars)}…';
  return t;
}

/// UTF-8 CSV (with BOM-less header) for 导出词汇.
String exportSubtitleVocabCsv(
  List<SubtitleVocabEntry> entries, {
  String title = '',
}) {
  String esc(String v) => '"${v.replaceAll('"', '""')}"';
  final StringBuffer b = StringBuffer();
  if (title.trim().isNotEmpty) b.writeln('# ${title.trim()}');
  b.writeln('word,count,rank,exam,new,gloss');
  for (final SubtitleVocabEntry e in entries) {
    b.writeln(
      '${esc(e.word)},${e.count},${e.rank ?? ''},${e.examTag},'
      '${e.isNew ? 1 : 0},${esc(e.gloss)}',
    );
  }
  return b.toString();
}
