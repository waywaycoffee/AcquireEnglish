import 'package:flutter/foundation.dart';

import '../../shared/presentation/perf/frame_jank_meter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../words/presentation/learned_vocabulary_provider.dart';
import '../../words/presentation/learner_level_provider.dart';
import '../data/reading_gloss.dart';
import '../data/reading_iplus1.dart';
import '../data/reading_vocab_lists.dart';
import '../domain/reading_doc.dart';
import 'reading_library_provider.dart';

/// Hard-word frontier for gloss / i+1. Tracks estimated vocabulary when known.
int readingFreqThresholdFromPrefs() => readingFreqThresholdResolved();

/// Top i+1 matches from the current bookshelf (builtin + user).
int _matchesRuns = 0;
Object? _lastLibrary;
Object? _lastLearned;
Object? _lastLists;
int? _lastThreshold;

final FutureProvider<List<ReadingIPlus1Match>> readingIPlus1MatchesProvider =
    FutureProvider<List<ReadingIPlus1Match>>((Ref ref) async {
  final ReadingLibraryState library = ref.watch(readingLibraryProvider);
  if (!library.ready) return const <ReadingIPlus1Match>[];
  final ReadingFrequencyLexicon lexicon =
      await ref.watch(readingFrequencyLexiconProvider.future);
  final ReadingVocabLists lists = ref.watch(readingVocabListsProvider);
  final Set<String> known = effectiveKnownWords(
    lists: lists,
    learned: ref.watch(learnedVocabularyProvider),
  );
  final int threshold = ref.watch(adaptiveReadingFreqThresholdProvider);
  if (FrameJankMeter.enabled) {
    _matchesRuns += 1;
    final bool libChanged = !identical(_lastLibrary, library);
    final bool learnedChanged = !identical(_lastLearned, known);
    final bool listsChanged = !identical(_lastLists, lists);
    final bool thrChanged = _lastThreshold != threshold;
    _lastLibrary = library;
    _lastLearned = known;
    _lastLists = lists;
    _lastThreshold = threshold;
    debugPrint('[perf] matches.run n=$_matchesRuns lib=$libChanged '
        'known=$learnedChanged lists=$listsChanged thr=$thrChanged '
        'docs=${library.all.length} known_n=${known.length}');
  }
  syncAdaptiveFreqThresholdToPrefs(threshold);
  final Map<String, double> progress = <String, double>{
    for (final String id in library.progress.keys)
      id: library.progress[id]?.percent ?? 0,
  };
  return compute(
    _rankBookshelf,
    (
      docs: library.all.toList(growable: false),
      lexicon: lexicon,
      threshold: threshold,
      known: known,
      focus: lists.focus,
      progress: progress,
    ),
  );
});

/// docId → 「生词 N」数字。
///
/// 首页「Reading covers」以前在 build 里对每本书线性扫一遍 matches，
/// 实测单次 ~76ms、一帧两次就是 150ms，直接把整页顶到 6fps。
/// 这里一次性建表（matches 变化时才重建），卡片侧退化成 O(1) 查表。
final Provider<Map<String, int?>> readingNewWordsByDocProvider =
    Provider<Map<String, int?>>((Ref ref) {
  final List<ReadingIPlus1Match> matches =
      ref.watch(readingIPlus1MatchesProvider).asData?.value ??
          const <ReadingIPlus1Match>[];
  final Map<String, int?> out = <String, int?>{};
  for (final ReadingIPlus1Match match in matches) {
    out[match.doc.id] =
        (match.unknownRate * match.doc.wordCount).round().clamp(0, 999);
  }
  debugPrint('[perf] newwordmap n=${out.length} matches=${matches.length}');
  return out;
});

List<ReadingIPlus1Match> _rankBookshelf(
  ({
    List<ReadingDoc> docs,
    ReadingFrequencyLexicon lexicon,
    int threshold,
    Set<String> known,
    Set<String> focus,
    Map<String, double> progress,
  }) input,
) => rankDocsForIPlus1(
  docs: input.docs,
  lexicon: input.lexicon,
  threshold: input.threshold,
  known: input.known,
  focus: input.focus,
  progressById: input.progress,
);
