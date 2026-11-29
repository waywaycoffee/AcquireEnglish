import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_ce/hive.dart';

import '../../sync/data/acquire_api_client.dart';
import '../../words/domain/syllabus_book.dart';
import '../../words/presentation/syllabus_books_provider.dart';
import '../domain/vocab_goal.dart';

const String kVocabGoalPrefsKey = 'vocab_knowledge_goal_id';

class VocabGoalNotifier extends Notifier<VocabGoal> {
  @override
  VocabGoal build() {
    if (!Hive.isBoxOpen('prefs')) return VocabGoal.gaokao;
    return VocabGoal.fromId(Hive.box<String>('prefs').get(kVocabGoalPrefsKey));
  }

  Future<void> setGoal(VocabGoal goal) async {
    state = goal;
    if (Hive.isBoxOpen('prefs')) {
      await Hive.box<String>('prefs').put(kVocabGoalPrefsKey, goal.id);
    }
    await ensureGoalBookDownloaded(goal);
  }

  /// Download exam core book when missing (progress card needs local words).
  Future<SyllabusBook?> ensureGoalBookDownloaded([VocabGoal? goal]) async {
    final VocabGoal g = goal ?? state;
    final SyllabusBooksState books = ref.read(syllabusBooksProvider);
    final SyllabusBook? existing = books.bookById(g.syllabusBookId);
    if (existing != null) return existing;
    try {
      final SyllabusBook book = await ref
          .read(acquireApiClientProvider)
          .downloadSyllabusBook(g.syllabusBookId);
      return ref.read(syllabusBooksProvider.notifier).saveImportedBook(
            book.copyWith(builtin: false),
          );
    } catch (_) {
      return null;
    }
  }
}

final vocabGoalProvider =
    NotifierProvider<VocabGoalNotifier, VocabGoal>(VocabGoalNotifier.new);
