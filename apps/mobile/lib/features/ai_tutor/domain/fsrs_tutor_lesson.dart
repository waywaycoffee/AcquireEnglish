import 'package:fsrs/fsrs.dart' as fsrs;
import '../../daily_review/domain/daily_review.dart';

const int minFsrsTutorItems = 5;
const int maxFsrsTutorItems = 9;
// The entry threshold is independent of the number of cards taught today.
// Allow roughly 100 seconds per card for recall, a model and spoken practice.
int fsrsTutorCardLimit(int minutes) =>
    (minutes * 3 ~/ 5).clamp(1, maxFsrsTutorItems);

String _fingerprint(String value) =>
    value.toLowerCase().replaceAll(RegExp('[^a-z0-9]+'), ' ').trim();

/// Each lesson uses a frozen snapshot of one real, gradeable FSRS card per
/// expression. In particular, the different practice modes share a prompt.
class FsrsTutorItem {
  const FsrsTutorItem({
    required this.source,
    required this.record,
    required this.text,
    required this.gloss,
    required this.example,
    required this.correction,
    required this.teacher,
    required this.collected,
    this.companionLine,
  });

  final ReviewSource source;
  final ReviewRecord record;
  final String text;
  final String gloss;
  final String example;
  final bool correction;
  final bool teacher;
  final int collected;
  final ReviewSourceLink? companionLine;

  String get sourceLabel => companionLine?.label ?? source.sourceLabel;
  String get correctionNote => companionLine?.chinese ?? source.chinese;

  bool get difficult =>
      record.lapses > 0 ||
      record.lastRating == fsrs.Rating.again.value ||
      record.lastRating == fsrs.Rating.hard.value;

  String get badge {
    if (correction) return '纠错重练';
    if (difficult) return '薄弱回顾';
    if (teacher) return '外教例句';
    return record.isNew ? '收藏新学' : '到期复习';
  }

  bool get _translate =>
      gloss.isNotEmpty && !gloss.toLowerCase().contains(text.toLowerCase());

  String? get _cloze {
    if (example.isEmpty) return null;
    final RegExp target = RegExp(
      '\\b${RegExp.escape(text)}\\b',
      caseSensitive: false,
    );
    return target.hasMatch(example) ? example.replaceAll(target, '____') : null;
  }

  String get prompt {
    if (correction) {
      if (source.origin == 'exam_error') return source.question.trim();
      final String? original = RegExp(
        r'原句[：:]\s*([^\n]+)',
      ).firstMatch(correctionNote)?.group(1);
      return original == null ? '上次这句话可以怎样说得更自然？' : '试着改一改这句话\n$original';
    }
    if (_translate) {
      return '换成英语，你会怎么说？\n$gloss';
    }
    final String? cloze = _cloze;
    if (cloze != null) return '补全这句话\n$cloze';
    return '回忆这句英语，试着说出它的意思\n$text';
  }

  String get hint {
    final List<String> words = RegExp(
      r"[A-Za-z]+(?:['’-][A-Za-z]+)*",
    ).allMatches(text).map((RegExpMatch word) => word[0]!).toList();
    if (words.isEmpty) return '回想上次遇见它的情景。';
    if (words.length == 1)
      return '首字母是 ${words.first[0].toUpperCase()}，共 ${words.first.length} 个字母。';
    return '试试用 “${words.first}…” 开头，一共 ${words.length} 个词。';
  }

  String get practice => correction
      ? '换一个场景，再用正确的表达说一次。'
      : text.contains(' ')
      ? '替换句中的一个细节，说说你自己的经历。'
      : '用 “$text” 说一句和你有关的话。';

  // Practice opens after reveal. Match the task above, even when an
  // accompanying example happens to read like a story.
  String get practicePrompt => correction
      ? 'Can you use the corrected expression in a new situation?'
      : text.contains(' ')
      ? 'Can you change one detail to make this about you?'
      : 'Can you tell me something about yourself using “$text”?';

  // Only the prompt type is spoken before reveal. Never send the learner's
  // original error, the translation, or a cloze answer to the voice service.
  String get spokenCue {
    if (correction) {
      return source.origin == 'exam_error'
          ? 'Can you answer this one in your own words?'
          : 'How would you fix this sentence?';
    }
    if (_translate) return 'How would you say that in English?';
    if (_cloze != null) return 'What fits in the gap?';
    return text.contains(' ')
        ? 'What does this mean? Try saying it another way.'
        : 'Can you use this word in a sentence?';
  }

  // Only send the target and a trusted English example to the voice lesson.
  // The learner's original error and grammar notes stay on this card.
  String get passage =>
      example.isEmpty || correction ? text : '$text\n$example';
}

int _compare(FsrsTutorItem a, FsrsTutorItem b) {
  int rank(FsrsTutorItem card) =>
      (card.record.isNew ? 8 : 0) +
      (card.correction ? 0 : 4) +
      (card.difficult ? 0 : 2) +
      (card.teacher ? 0 : 1);
  int result = rank(a).compareTo(rank(b));
  if (result == 0) {
    result = a.record.isNew
        ? b.collected.compareTo(a.collected)
        : a.record.card.due.compareTo(b.record.card.due);
  }
  if (result == 0) {
    // Prefer the speaking mode when a lemma has equivalent due cards.
    result = (a.source.cardType == 'speak' ? 0 : 1).compareTo(
      b.source.cardType == 'speak' ? 0 : 1,
    );
  }
  return result == 0 ? a.source.key.compareTo(b.source.key) : result;
}

List<FsrsTutorItem> fsrsTutorItems({
  required List<ReviewSource> sources,
  required DailyReviewState state,
  required DateTime now,
  Map<String, int> collectedAt = const <String, int>{},
  Map<String, ReviewSourceLink> companionLines = const {},
}) {
  if (state.storageError != null) return const <FsrsTutorItem>[];
  final Map<String, FsrsTutorItem> candidates = <String, FsrsTutorItem>{};
  int allowance =
      state.dailyNewLimit - (state.days[reviewDayKey(now)]?.newLearned ?? 0);
  for (final ReviewSource source in sources) {
    final ReviewRecord? record = state.records[source.key];
    if (record == null ||
        source.kind == ReviewKind.skill ||
        (!record.isNew && record.card.due.isAfter(now)))
      continue;
    final bool exam = source.origin == 'exam_error';
    // Old mistake-book entries without a model used the prompt as an answer.
    // Ordinary favorites and legitimate questions can have identical sides.
    if (exam && source.answer.trim() == source.question.trim()) continue;
    final ReviewSourceLink? line =
        source.origin == 'favorite' && source.key.startsWith('entry:')
        ? companionLines[source.question]
        : null;
    final bool correction =
        exam || (line?.label ?? source.sourceLabel).contains('外教纠错');
    final bool teacher =
        line != null ||
        source.origin == 'ai_tutor' ||
        source.sourceLabel.contains('外教伴读') ||
        (source.episodeId?.startsWith('companion:') ?? false);
    // Do not let a freshly imported textbook fill up a personal review lesson.
    if (record.isNew &&
        (allowance <= 0 ||
            !(correction || teacher || source.origin == 'favorite')))
      continue;
    final bool headword =
        source.kind == ReviewKind.word ||
        source.cardType != null ||
        source.key.startsWith('entry:');
    // Favorite sentences use a normalized word as their FSRS key. Restore
    // original casing and punctuation only when the whole example matches.
    // Older cards sometimes included both the error and the model answer.
    final bool useOriginal =
        source.kind == ReviewKind.sentence &&
        (teacher || correction) &&
        source.english.trim().isNotEmpty &&
        _fingerprint(source.english) == _fingerprint(source.question);
    final String text =
        (line?.english ??
                (exam
                    ? source.answer
                    : useOriginal
                    ? source.english
                    : headword
                    ? source.question
                    : source.english.trim().isNotEmpty
                    ? source.english
                    : source.answer))
            .trim();
    if (text.isEmpty ||
        text.length > 320 ||
        !RegExp('[A-Za-z]').hasMatch(text) ||
        text.contains('://'))
      continue;
    final String key = _fingerprint(text);
    if (key.isEmpty) continue;
    final String example =
        (line?.english ??
                (source.english.trim().isEmpty
                    ? source.exampleEn
                    : source.english))
            .trim();
    final FsrsTutorItem item = FsrsTutorItem(
      source: source,
      companionLine: line,
      record: record,
      text: text,
      gloss: (headword ? source.answer : source.chinese).trim(),
      example:
          !correction &&
              example.length <= 320 &&
              _fingerprint(example) != key &&
              RegExp('[A-Za-z]').hasMatch(example)
          ? example
          : '',
      correction: correction,
      teacher: teacher,
      collected:
          collectedAt[source.question.trim().toLowerCase()] ??
          collectedAt[text.toLowerCase()] ??
          record.addedAt.millisecondsSinceEpoch,
    );
    final FsrsTutorItem? prior = candidates[key];
    if (prior == null || _compare(item, prior) < 0) candidates[key] = item;
  }
  final List<FsrsTutorItem> sorted = candidates.values.toList()..sort(_compare);
  return <FsrsTutorItem>[
    for (final FsrsTutorItem item in sorted)
      if (!item.record.isNew || allowance-- > 0) item,
  ];
}
