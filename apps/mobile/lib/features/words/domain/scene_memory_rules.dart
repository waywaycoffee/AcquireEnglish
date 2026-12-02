import '../presentation/word_book_provider.dart';
import 'sm2_scheduler.dart';
import 'syllabus_book.dart';
import 'vocab_card_kind.dart';
import 'vocab_entry.dart';

/// Placeholder episode id written by lightweight `/api/vocab` pull.
const String kRemoteCloudEpisodeId = 'remote';

/// True when this occurrence came from a real video / reading / novel / scene,
/// not a cloud stub without watch metadata.
bool isRealSceneOccurrence(WordOccurrence occurrence) {
  final String id = occurrence.episodeId.trim();
  if (id.isEmpty || id == kRemoteCloudEpisodeId) return false;
  if (occurrence.course.trim() == '云同步') return false;
  return true;
}

/// Favorited lemma that has at least one real scene (字幕 / 阅读 / 拍照 / 漫剧).
bool hasRealSceneEncounter(WordEntry entry) =>
    entry.occurrences.any(isRealSceneOccurrence);

/// Active 《情景记忆》 queue: favorited + real scene + not yet「我已学会」.
bool isActiveSceneMemoryWord(WordEntry entry) {
  if (!entry.favorite) return false;
  if (!hasRealSceneEncounter(entry)) return false;
  if (isSceneMemoryLearned(entry)) return false;
  return true;
}

/// 「我已学会」: still keep the card under 情景记忆, but stop highlighting.
bool isSceneMemoryLearned(WordEntry entry) {
  if (!entry.favorite && entry.occurrences.isEmpty) return false;
  if (entry.scheduleStatus == VocabScheduleStatus.archived) return true;
  return entry.mastery == WordMastery.known ||
      entry.mastery == WordMastery.mastered;
}

/// Should still paint yellow「生词」highlight in every scene.
bool shouldHighlightSceneFavorite(WordEntry entry) {
  if (!entry.favorite) return false;
  if (entry.kind != VocabCardKind.word) return false;
  if (isSceneMemoryLearned(entry)) return false;
  return true;
}

/// Distinct real scenes (video / article / novel / photo).
int realSceneCount(WordEntry entry) {
  final Set<String> keys = <String>{};
  for (final WordOccurrence o in entry.occurrences) {
    if (!isRealSceneOccurrence(o)) continue;
    final String key = o.episodeId.trim().isNotEmpty
        ? o.episodeId.trim()
        : '${o.course.trim()}|${o.episode.trim()}';
    if (key.isNotEmpty) keys.add(key);
  }
  return keys.length;
}

/// Sum of per-scene hit counts across real occurrences (字幕 / 正文曝光).
int realEncounterTimes(WordEntry entry) {
  int total = 0;
  for (final WordOccurrence o in entry.occurrences) {
    if (!isRealSceneOccurrence(o)) continue;
    total += o.count < 1 ? 1 : o.count;
  }
  return total;
}

/// Syllabus / custom books (excluding 《情景记忆》 itself) that contain [lemma].
List<String> wordBookTitlesForLemma(
  String lemma,
  Iterable<SyllabusBook> books,
) {
  final String key = lemma.trim().toLowerCase();
  if (key.isEmpty) return const <String>[];
  final List<String> titles = <String>[];
  final Set<String> seen = <String>{};
  for (final SyllabusBook book in books) {
    if (isSceneMemoryBookId(book.id)) continue;
    final bool hit = book.words.any(
      (SyllabusWord w) => w.word.trim().toLowerCase() == key,
    );
    if (!hit) continue;
    final String title = book.title.trim().isEmpty ? book.id : book.title.trim();
    if (seen.add(title)) titles.add(title);
  }
  return titles;
}

/// Build a real-ish occurrence from lightweight cloud vocab fields when possible.
WordOccurrence? occurrenceFromCloudVocab({
  required String? courseId,
  required String? lessonId,
  required String? contextSentence,
}) {
  final String lesson = (lessonId ?? '').trim();
  final String course = (courseId ?? '').trim();
  final String sentence = (contextSentence ?? '').trim();
  if (lesson.isEmpty || lesson == kRemoteCloudEpisodeId) {
    return null;
  }
  final String lineKey = lesson;
  return WordOccurrence(
    episodeId: lesson,
    course: course.isEmpty ? '云端情景' : course,
    episode: '',
    time: '',
    sentence: sentence,
    chinese: '',
    count: 1,
    lineKeys: <String>[lineKey],
    contexts: <WordContext>[
      WordContext(
        lineKey: lineKey,
        time: '',
        sentence: sentence,
        chinese: '',
        count: 1,
      ),
    ],
  );
}
