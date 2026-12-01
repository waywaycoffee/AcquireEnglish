import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_ce/hive.dart';

import '../../sync/data/acquire_api_client.dart';
import '../../words/domain/syllabus_book.dart';
import '../../words/presentation/syllabus_books_provider.dart';
import '../domain/vocab_goal.dart';

const String kVocabGoalPrefsKey = 'vocab_knowledge_goal_id';

/// Full illustrated lexicon (情景插画词书). Media blobs live on OSS under
/// `media/misc/word_atlas/`; the App streams via MEDIA_PUBLIC_BASE.
const String kIllustratedAtlasBookId = 'word_atlas';

const List<String> kIllustratedAtlasCefrBookIds = <String>[
  'word_atlas_a1',
  'word_atlas_a2',
  'word_atlas_b1',
  'word_atlas_b2',
  'word_atlas_c1',
  'word_atlas_c2',
];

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
    // Companion art pack — does not replace the exam goal book.
    await ensureIllustratedAtlasBookDownloaded();
  }

  /// Download exam core book when missing (progress card needs local words).
  ///
  /// Also refreshes a local copy that still lacks scene `topic` tags (older
  /// downloads dumped most lemmas into「其他常用」).
  Future<SyllabusBook?> ensureGoalBookDownloaded([VocabGoal? goal]) async {
    final VocabGoal g = goal ?? state;
    final SyllabusBooksState books = ref.read(syllabusBooksProvider);
    final SyllabusBook? existing = books.bookById(g.syllabusBookId);
    if (existing != null && !_needsSceneTopicRefresh(existing)) {
      return existing;
    }
    try {
      final SyllabusBook book = await ref
          .read(acquireApiClientProvider)
          .downloadSyllabusBook(g.syllabusBookId);
      return await ref.read(syllabusBooksProvider.notifier).saveImportedBook(
            book.copyWith(builtin: false),
          );
    } catch (_) {
      return existing;
    }
  }

  /// True when fewer than half the lemmas carry a scene/topic tag.
  static bool _needsSceneTopicRefresh(SyllabusBook book) {
    if (book.words.isEmpty) return true;
    final int tagged = book.words
        .where((SyllabusWord w) => w.topic.trim().isNotEmpty)
        .length;
    return tagged * 2 < book.words.length;
  }

  /// Ensure the illustrated companion lexicon is on device for word-card art.
  ///
  /// Keeps the user's active exam book (e.g. 高考) unchanged; only installs
  /// `word_atlas` (or CEFR slices) so lemma → image lookup works.
  Future<SyllabusBook?> ensureIllustratedAtlasBookDownloaded() async {
    final SyllabusBooksNotifier shelf = ref.read(syllabusBooksProvider.notifier);
    final SyllabusBooksState books = ref.read(syllabusBooksProvider);
    final SyllabusBook? full = books.bookById(kIllustratedAtlasBookId);
    if (full != null && full.words.isNotEmpty) {
      return full;
    }
    final AcquireApiClient api = ref.read(acquireApiClientProvider);
    try {
      final SyllabusBook book = await api.downloadSyllabusBook(
        kIllustratedAtlasBookId,
        receiveTimeout: const Duration(seconds: 120),
      );
      return await shelf.saveImportedBook(book.copyWith(builtin: false));
    } catch (_) {
      // Fall back to CEFR packs so partial art still lands.
      SyllabusBook? last;
      for (final String id in kIllustratedAtlasCefrBookIds) {
        if (books.bookById(id) != null) continue;
        try {
          final SyllabusBook part = await api.downloadSyllabusBook(
            id,
            receiveTimeout: const Duration(seconds: 90),
          );
          last = await shelf.saveImportedBook(part.copyWith(builtin: false));
        } catch (_) {
          continue;
        }
      }
      return last ?? ref.read(syllabusBooksProvider).bookById(
            kIllustratedAtlasBookId,
          );
    }
  }
}

final vocabGoalProvider =
    NotifierProvider<VocabGoalNotifier, VocabGoal>(VocabGoalNotifier.new);
