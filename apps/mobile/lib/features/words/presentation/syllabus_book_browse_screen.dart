import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../daily_review/domain/daily_review.dart';
import '../../daily_review/domain/vocab_unified_queue.dart';
import '../../daily_review/presentation/daily_review_provider.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../domain/syllabus_book.dart';
import 'learned_vocabulary_provider.dart';
import 'syllabus_books_provider.dart';
import 'word_book_provider.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';

/// Read-only word list for a syllabus book (home / shelf browse).
///
/// Does **not** switch [SyllabusBooksState.activeBookId] — 《情景记忆》 and the
/// chosen system book can both be opened without replacing each other.
class SyllabusBookBrowseScreen extends ConsumerStatefulWidget {
  const SyllabusBookBrowseScreen({super.key, required this.bookId});

  final String bookId;

  @override
  ConsumerState<SyllabusBookBrowseScreen> createState() =>
      _SyllabusBookBrowseScreenState();
}

class _SyllabusBookBrowseScreenState
    extends ConsumerState<SyllabusBookBrowseScreen> {
  bool _learnedList = false;

  @override
  Widget build(BuildContext context) {
    final String bookId = widget.bookId;
    final SyllabusBooksState state = ref.watch(syllabusBooksProvider);
    final SyllabusBook? book = state.bookById(bookId);
    final bool scene = isSceneMemoryBookId(bookId);
    final Map<String, ReviewRecord> records = ref.watch(
      dailyReviewProvider.select((DailyReviewState s) => s.records),
    );
    final Set<String> learnedLemmas = ref.watch(learnedVocabularyProvider);
    final List<WordEntry> favorites = ref.watch(wordBookProvider);
    final Map<String, WordEntry> byLemma = <String, WordEntry>{
      for (final WordEntry entry in favorites) normalizeWord(entry.word): entry,
    };
    final DateTime now = DateTime.now();

    if (book == null) {
      return Scaffold(
        backgroundColor: AppDesignTokens.softWhite,
        appBar: AppBar(
          leading: secondaryBackLeading(context),
          backgroundColor: AppDesignTokens.appWhite,
          title: Text(scene ? kSceneMemoryBookTitle : '词书'),
        ),
        body: Center(
          child: Text(
            scene ? '还没有收藏词，去学习里把生词学会吧' : '词书不存在或尚未下载',
            style: TextStyle(color: AppDesignTokens.textSecondary),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: AppDesignTokens.softWhite,
      appBar: AppBar(
        leading: secondaryBackLeading(context),
        backgroundColor: AppDesignTokens.appWhite,
        foregroundColor: AppDesignTokens.textPrimary,
        title: Text(book.title),
        actions: <Widget>[
          if (scene)
            TextButton(
              onPressed: () => context.push('/words?favorites=1'),
              child: const Text('情景详情'),
            ),
        ],
      ),
      body: book.words.isEmpty
          ? Center(
              child: Text(
                scene ? '收藏的词会出现在这里' : '这本书还没有词条',
                style: TextStyle(color: AppDesignTokens.textSecondary),
              ),
            )
          : _WordLists(
              book: book,
              learnedList: _learnedList,
              onChanged: (bool learned) =>
                  setState(() => _learnedList = learned),
              knownFlags: <bool>[
                for (final SyllabusWord entry in book.words)
                  syllabusWordIsLearned(
                    bookMarked:
                        state.learnedByBook[book.id]?.contains(entry.word) ??
                        false,
                    inLearnedSet: learnedLemmas.contains(
                      normalizeWord(entry.word),
                    ),
                    knownLemma: isKnownLemma(
                      normalizeWord(entry.word),
                      entry: byLemma[normalizeWord(entry.word)],
                      records: records,
                      now: now,
                    ),
                    deepMaster: isThoroughlyMastered(
                      lemma: normalizeWord(entry.word),
                      records: records,
                      now: now,
                    ),
                  ),
              ],
              deepFlags: <bool>[
                for (final SyllabusWord entry in book.words)
                  isThoroughlyMastered(
                    lemma: normalizeWord(entry.word),
                    records: records,
                    now: now,
                  ),
              ],
            ),
    );
  }
}

class _WordLists extends StatelessWidget {
  const _WordLists({
    required this.book,
    required this.learnedList,
    required this.onChanged,
    required this.knownFlags,
    required this.deepFlags,
  });

  final SyllabusBook book;
  final bool learnedList;
  final ValueChanged<bool> onChanged;
  final List<bool> knownFlags;
  final List<bool> deepFlags;

  @override
  Widget build(BuildContext context) {
    final List<SyllabusWord> visible = syllabusWordsInList(
      words: book.words,
      learned: knownFlags,
      wantLearned: learnedList,
    );
    final int learnedCount = knownFlags.where((bool known) => known).length;
    final int unlearnedCount = book.words.length - learnedCount;
    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Row(
            children: <Widget>[
              Expanded(
                child: _ListChip(
                  label: '未学 $unlearnedCount',
                  selected: !learnedList,
                  onTap: () => onChanged(false),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _ListChip(
                  label: '已学 $learnedCount',
                  selected: learnedList,
                  onTap: () => onChanged(true),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: visible.isEmpty
              ? Center(
                  child: Text(
                    learnedList ? '这本词书还没有学会的词' : '这本词书的词都学会了',
                    style: TextStyle(color: AppDesignTokens.textSecondary),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                  itemCount: visible.length,
                  separatorBuilder: (_, __) =>
                      Divider(height: 1, color: AppDesignTokens.borderGray),
                  itemBuilder: (BuildContext context, int index) {
                    final SyllabusWord entry = visible[index];
                    final int source = book.words.indexOf(entry);
                    final bool deepMaster =
                        source >= 0 &&
                        source < deepFlags.length &&
                        deepFlags[source];
                    return ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                      title: Text(
                        entry.word,
                        style: TextStyle(
                          color: learnedList
                              ? AppDesignTokens.brandGreen
                              : AppDesignTokens.textPrimary,
                          fontWeight: FontWeight.w700,
                          fontSize: 17,
                        ),
                      ),
                      subtitle: entry.gloss.isEmpty
                          ? null
                          : Text(
                              entry.gloss,
                              style: TextStyle(
                                color: AppDesignTokens.textSecondary,
                              ),
                            ),
                      trailing: learnedList
                          ? Tooltip(
                              message: deepMaster ? '深度掌握' : '已掌握',
                              child: Icon(
                                deepMaster
                                    ? Icons.auto_awesome
                                    : Icons.auto_awesome_outlined,
                                color: AppDesignTokens.brandGreen,
                                size: 20,
                              ),
                            )
                          : null,
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _ListChip extends StatelessWidget {
  const _ListChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected
          ? AppDesignTokens.navAccentSoft
          : AppDesignTokens.appWhite,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: selected
                  ? AppDesignTokens.navAccent
                  : AppDesignTokens.textSecondary,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
    );
  }
}

bool syllabusWordIsLearned({
  required bool bookMarked,
  required bool inLearnedSet,
  required bool knownLemma,
  required bool deepMaster,
}) => bookMarked || inLearnedSet || knownLemma || deepMaster;

List<SyllabusWord> syllabusWordsInList({
  required List<SyllabusWord> words,
  required List<bool> learned,
  required bool wantLearned,
}) {
  final List<SyllabusWord> out = <SyllabusWord>[];
  final int count = words.length < learned.length
      ? words.length
      : learned.length;
  for (int i = 0; i < count; i++) {
    if (learned[i] == wantLearned) out.add(words[i]);
  }
  return out;
}

String syllabusBookBrowseRoute(String bookId) =>
    '/words/syllabus/browse?book=${Uri.encodeComponent(bookId)}';
