import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../authentication/presentation/account_storage.dart';
import '../../authentication/presentation/auth_session.dart';
import '../../daily_review/data/memory_item_store.dart';
import '../../daily_review/domain/daily_review.dart';
import '../../daily_review/domain/memory_item.dart';
import '../../daily_review/presentation/daily_review_provider.dart';
import '../../exam/data/exam_error_book_store.dart';
import '../domain/companion_dialogue.dart';
import '../domain/companion_review.dart';

/// The sentence practice route can open this book even after today's quota.
Map<String, String> bookLessonReviewQuery(String bookId) => <String, String>{
  'practice': '1',
  'kind': ReviewKind.sentence.name,
  'sourceEpisode': 'reading:${bookId.trim()}',
};

String _normalized(String text) => text
    .trim()
    .toLowerCase()
    .replaceAll('’', "'")
    .replaceAll(RegExp(r'\s+'), ' ')
    .replaceFirst(RegExp(r'[.!?。！？…]+$'), '')
    .trim();

String bookMistakeId(String book, String question, String expected) =>
    companionKey(['book-lesson', book.trim(), _normalized(question), _normalized(expected)]);

final RegExp _nonAnswer = RegExp(
  '^(?:(?:please )?(?:skip(?: (?:it|this|this one))?|pass|next(?: question)?|hint|repeat|not sure|no idea)(?:,? please)?|'
  '跳过|下一题|提示|听不清|没听清|没有听清|不确定|没听懂|再来一次|'
  r'\[?(?:inaudible|unclear|noise|silence|未识别|听不清)\]?)$',
);

/// Call only after a quiz choice has been resolved and graded as incorrect.
/// [answer] must be the selected option text, never an interim ASR transcript.
Future<void> saveBookLessonMistake(
  WidgetRef ref, {
  required String bookId,
  required String title,
  required String question,
  required String answer,
  required String correct,
  required String evidence,
  required String word,
}) async {
  final String choice = _normalized(answer);
  final String expected = _normalized(correct);
  final String prompt = _normalized(question);
  if (bookId.trim().isEmpty ||
      prompt.isEmpty ||
      expected.isEmpty ||
      choice.isEmpty ||
      choice == expected ||
      _nonAnswer.hasMatch(choice) ||
      asksForReadingHelp(choice) ||
      reviewReadingTranscript(choice)) {
    return;
  }

  final String id = bookMistakeId(bookId, prompt, expected);
  final String key = 'examerr:$id';
  final ExamErrorItem? previous = ref
      .read(examErrorBookProvider)
      .where((ExamErrorItem item) => item.id == id)
      .firstOrNull;
  if (previous?.mastered == true) {
    await ref.read(examErrorBookProvider.notifier).setMastered(id, false);
    if (!ref.context.mounted) return;
  }
  if ((previous?.addedToFsrs ?? false) &&
      ref.read(memoryItemStoreProvider).any((MemoryItem e) => e.key == key)) {
    return;
  }

  final String book = title.trim().isEmpty ? '绘本伴读' : title.trim();
  final String line = evidence.trim();
  final String focus = word.trim().isEmpty ? '' : '重点词 · ${word.trim()}';
  final ExamErrorItem mistake =
      previous ??
      ExamErrorItem(
        id: id,
        familyId: '',
        skill: 'reading',
        prompt: '《$book》\n${question.trim()}',
        wrongAnswer: answer.trim(),
        correctAnswer: correct.trim(),
        note: <String>[
          if (line.isNotEmpty) line,
          if (focus.isNotEmpty) focus,
        ].join('\n'),
        createdAtMs: ref.read(reviewClockProvider)().millisecondsSinceEpoch,
      );

  // Reuse the exam error book's card identity. Keep wrong answers off the
  // card, and don't manufacture an FSRS grade for a reading quiz.
  final MemoryItem card = MemoryItem(
    key: key,
    kind: ReviewKind.sentence,
    question: mistake.prompt,
    answer: mistake.correctAnswer,
    english: line.isEmpty ? mistake.correctAnswer : line,
    chinese: focus,
    sourceLabel: '绘本伴读 · $book',
    episodeId: 'reading:${bookId.trim()}',
    origin: 'exam_error',
    createdAtMs: mistake.createdAtMs,
  );
  await ref.read(_saveLessonProvider)(mistake, card, isNew: previous == null);
}

typedef _SaveLesson =
    Future<void> Function(ExamErrorItem, MemoryItem, {required bool isNew});

// The child may leave the lesson before Hive finishes writing. Finish the
// save on the same account without retaining a widget across async gaps.
final Provider<_SaveLesson> _saveLessonProvider = Provider<_SaveLesson>((
  Ref ref,
) {
  final String account = ref.watch(studyAccountProvider);
  // Authenticated sessions without an email cannot safely use the guest box.
  bool active() =>
      ref.mounted &&
      ref.read(studyAccountProvider) == account &&
      (account.isNotEmpty || !ref.read(authSessionProvider).isLoggedIn);
  return (ExamErrorItem mistake, MemoryItem card, {required bool isNew}) async {
    if (!active()) throw StateError('暂时无法确认学习账号，请稍后重试。');
    if (isNew) {
      await ref.read(examErrorBookProvider.notifier).add(mistake);
      if (!active()) return;
    }
    await ref.read(memoryItemStoreProvider.notifier).upsert(card);
    if (!active()) return;
    await ref.read(dailyReviewProvider.notifier).reviewToday(card.key);
    if (!active()) return;
    await ref.read(examErrorBookProvider.notifier).markFsrs(mistake.id);
  };
});
