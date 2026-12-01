import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../daily_review/domain/daily_review.dart';
import '../../daily_review/domain/vocab_unified_queue.dart';
import '../../daily_review/presentation/daily_review_provider.dart';
import '../../words/domain/syllabus_book.dart';
import '../../words/presentation/syllabus_books_provider.dart';
import '../data/vocab_goal_store.dart';
import 'vocab_galaxy_layout.dart';
import 'vocab_galaxy_view.dart';
import 'vocab_star_word_card.dart';
import 'vocab_theme.dart';

/// 02 单词图谱 — Word-Atlas-style spiral star map of the active word book.
class VocabGraphTab extends ConsumerStatefulWidget {
  const VocabGraphTab({super.key});

  @override
  ConsumerState<VocabGraphTab> createState() => _VocabGraphTabState();
}

class _VocabGraphTabState extends ConsumerState<VocabGraphTab> {
  String? _layoutBookId;
  VocabGalaxyLayout? _layout;

  VocabGalaxyLayout _layoutFor(SyllabusBook book) {
    if (_layout != null && _layoutBookId == book.id) {
      return _layout!;
    }
    final VocabGalaxyLayout built = layoutVocabGalaxy(book);
    _layoutBookId = book.id;
    _layout = built;
    return built;
  }

  @override
  Widget build(BuildContext context) {
    final DailyReviewState review = ref.watch(dailyReviewProvider);
    final DateTime now = DateTime.now();
    final SyllabusBooksState books = ref.watch(syllabusBooksProvider);
    final SyllabusBook? book = books.activeBook ??
        books.bookById(ref.watch(vocabGoalProvider).syllabusBookId);

    if (book == null || book.words.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                '词汇星图',
                style: TextStyle(
                  color: VocabTheme.textPrimary,
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                '先下载词书（推荐情景插画词书），学过的词会在星图中点亮。',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: VocabTheme.textSecondary,
                  height: 1.45,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                style: VocabTheme.primaryButton,
                onPressed: () => context.push('/words/syllabus'),
                child: const Text('去选词书'),
              ),
            ],
          ),
        ),
      );
    }

    final VocabGalaxyLayout layout = _layoutFor(book);
    final List<VocabStarState> states = <VocabStarState>[
      for (final VocabGalaxyStar star in layout.stars)
        _starState(star.word, review.records, now),
    ];
    final int lit = states.where((VocabStarState s) => s >= 1).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'ACQUIRE · ATLAS',
                style: TextStyle(
                  color: VocabTheme.accent,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.5,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '词汇星图',
                style: TextStyle(
                  color: VocabTheme.textPrimary,
                  fontSize: 24,
                  fontWeight: FontWeight.w900,
                  height: 1.1,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${book.title} · ${layout.topics.length} 话题臂',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: VocabTheme.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(22),
              child: VocabGalaxyView(
                layout: layout,
                states: states,
                litCount: lit,
                onTapWord: (String word) {
                  openVocabStarWordCard(
                    context: context,
                    ref: ref,
                    rawWord: word,
                    book: book,
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }
}

VocabStarState _starState(
  String word,
  Map<String, ReviewRecord> records,
  DateTime now,
) {
  if (isKnownLemma(word, records: records, now: now)) {
    return 2;
  }
  if (reviewRecordsForLemma(word, records).isNotEmpty) {
    return 1;
  }
  return 0;
}
