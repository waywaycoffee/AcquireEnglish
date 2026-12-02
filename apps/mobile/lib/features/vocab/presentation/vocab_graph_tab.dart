import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../daily_review/domain/daily_review.dart';
import '../../daily_review/domain/vocab_unified_queue.dart';
import '../../daily_review/presentation/daily_review_provider.dart';
import '../../words/domain/syllabus_book.dart';
import '../../words/domain/word_review_settings.dart';
import '../../words/presentation/syllabus_books_provider.dart';
import '../../words/presentation/word_book_provider.dart';
import '../data/vocab_goal_store.dart';
import 'vocab_galaxy_layout.dart';
import 'vocab_galaxy_view.dart';
import 'vocab_star_word_card.dart';
import 'vocab_theme.dart';

/// 02 单词图谱 — Word-Atlas-style spiral star map of the active word book.
class VocabGraphTab extends ConsumerStatefulWidget {
  const VocabGraphTab({
    super.key,
    this.visible = true,
  });

  /// False when hub IndexedStack shows another tab — galaxy pauses paint/pulse.
  final bool visible;

  @override
  ConsumerState<VocabGraphTab> createState() => _VocabGraphTabState();
}

class _VocabGraphTabState extends ConsumerState<VocabGraphTab> {
  String? _layoutBookId;
  VocabGalaxyLayout? _layout;
  bool _layoutQueued = false;

  void _queueLayout(SyllabusBook book, Set<String> preferredLemmas) {
    if (_layout != null && _layoutBookId == book.id) return;
    if (_layoutQueued && _layoutBookId == book.id) return;
    if (_layoutBookId != book.id) {
      _layout = null;
    }
    _layoutBookId = book.id;
    _layoutQueued = true;
    // Build spiral off the first paint frame so opening 图谱 cannot SIGKILL
    // the hub while layout + star states run on a large exam book.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_layoutBookId != book.id) return;
      final VocabGalaxyLayout built = layoutVocabGalaxy(
        book,
        preferredLemmas: preferredLemmas,
      );
      setState(() {
        _layout = built;
        _layoutQueued = false;
      });
    });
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

    final Set<String> preferredLemmas = <String>{
      for (final String key in review.records.keys)
        if (lemmaFromAnyReviewKey(key) case final String lemma)
          if (lemma.isNotEmpty) lemma,
    };
    _queueLayout(book, preferredLemmas);
    final VocabGalaxyLayout? layout = (_layoutBookId == book.id) ? _layout : null;
    if (layout == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const SizedBox(
              width: 28,
              height: 28,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
            const SizedBox(height: 12),
            Text(
              '正在绘制星图…',
              style: TextStyle(
                color: VocabTheme.textSecondary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      );
    }

    final List<VocabStarState> states = <VocabStarState>[
      for (final VocabGalaxyStar star in layout.stars)
        starStateForGalaxy(star.word, review.records, now),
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
              child: TickerMode(
                enabled: widget.visible,
                child: VocabGalaxyView(
                  layout: layout,
                  states: states,
                  litCount: lit,
                  visible: widget.visible,
                  onTapWord: (String word) {
                    unawaited(
                      openVocabStarWordCard(
                        context: context,
                        ref: ref,
                        rawWord: word,
                        book: book,
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Galaxy star tint — keyed FSRS lookups only (never scan all review rows).
///
/// Calling [reviewRecordsForLemma] per star is O(stars × records) and was
/// SIGKILLing `/vocab` 图谱 on large exam books + dense review maps.
VocabStarState starStateForGalaxy(
  String word,
  Map<String, ReviewRecord> records,
  DateTime now,
) {
  if (isKnownLemma(word, records: records, now: now)) {
    return 2;
  }
  if (_hasKeyedReviewForLemma(word, records)) {
    return 1;
  }
  return 0;
}

bool _hasKeyedReviewForLemma(
  String rawLemma,
  Map<String, ReviewRecord> records,
) {
  final String lemma = normalizeWord(rawLemma);
  if (lemma.isEmpty) return false;
  if (records.containsKey(legacyWordFsrsKey(lemma))) return true;
  for (final WordPracticeMode mode in WordPracticeMode.values) {
    if (records.containsKey(vocabFsrsKey(lemma, mode))) return true;
  }
  return false;
}
