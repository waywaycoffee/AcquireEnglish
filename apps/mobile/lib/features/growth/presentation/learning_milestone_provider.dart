import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../home/presentation/learning_dashboard_provider.dart';
import '../../vocab/data/vocab_goal_store.dart';
import '../../words/domain/syllabus_book.dart';
import '../../words/presentation/syllabus_books_provider.dart';
import '../domain/learning_milestone_progress.dart';
import 'growth_provider.dart';

final Provider<LearningJourneySnapshot> learningJourneyProvider =
    Provider<LearningJourneySnapshot>((Ref ref) {
  final LearningActivityState activity = ref.watch(learningActivityProvider);
  final UserGrowth growth = ref.watch(userGrowthProvider);
  final SyllabusBooksState books = ref.watch(syllabusBooksProvider);
  final String goalBookId = ref.watch(vocabGoalProvider).syllabusBookId;

  final SyllabusBook? book = books.activeBook ?? books.bookById(goalBookId);
  LearningBookProgress? bookProgress;
  if (book != null && book.wordCount > 0) {
    final int learned = books.learnedCount(book.id);
    bookProgress = LearningBookProgress(
      bookId: book.id,
      title: book.title,
      learned: learned.clamp(0, book.wordCount),
      total: book.wordCount,
      complete: books.isComplete(book),
    );
  }

  final int mastered = growth.thoroughMasteredCount > 0
      ? growth.thoroughMasteredCount
      : growth.activeVocabCount;

  return buildLearningJourneySnapshot(
    totalStudyMinutes: activity.totalStudyMinutes,
    totalListenMinutes: activity.totalVideoStudyMinutes,
    totalStudyDays: activity.totalStudyDays,
    masteredWords: mastered,
    book: bookProgress,
  );
});
