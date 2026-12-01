import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../router/app_router.dart';
import '../../daily_review/domain/daily_review.dart';
import '../../daily_review/domain/vocab_unified_queue.dart';
import '../../daily_review/presentation/daily_review_provider.dart';
import '../../daily_review/presentation/syllabus_overlap_dialog.dart';
import '../../reading/data/reading_gloss.dart';
import '../../words/domain/syllabus_book.dart';
import '../../words/domain/word_review_settings.dart';
import '../../words/presentation/learner_level_provider.dart';
import '../../words/presentation/syllabus_books_provider.dart';
import '../../words/presentation/word_book_cover.dart';
import '../../words/presentation/word_book_library_theme.dart';
import '../../words/presentation/word_review_settings_provider.dart';
import '../data/vocab_goal_store.dart';
import '../domain/vocab_goal.dart';
import 'vocab_theme.dart';

enum VocabStudyMethod {
  sequential,
  shuffle,
  roots,
  scenes,
  chunks,
  recent,
}

extension VocabStudyMethodX on VocabStudyMethod {
  String get label => switch (this) {
        VocabStudyMethod.sequential => '按顺序背',
        VocabStudyMethod.shuffle => '打乱顺序',
        VocabStudyMethod.roots => '词根词缀',
        VocabStudyMethod.scenes => '场景分类',
        VocabStudyMethod.chunks => '语块背诵',
        VocabStudyMethod.recent => '近期遇到',
      };

  IconData get icon => switch (this) {
        VocabStudyMethod.sequential => Icons.format_list_numbered_rounded,
        VocabStudyMethod.shuffle => Icons.shuffle_rounded,
        VocabStudyMethod.roots => Icons.hub_outlined,
        VocabStudyMethod.scenes => Icons.place_outlined,
        VocabStudyMethod.chunks => Icons.chat_bubble_outline_rounded,
        VocabStudyMethod.recent => Icons.schedule_rounded,
      };
}

/// 01 今日背单词 — book picker · progress · CTA · study methods.
class VocabTodayTab extends ConsumerWidget {
  const VocabTodayTab({
    required this.selectedMethod,
    required this.onSelectMethod,
    required this.onOpenGraph,
    required this.onOpenList,
    super.key,
  });

  final VocabStudyMethod selectedMethod;
  final ValueChanged<VocabStudyMethod> onSelectMethod;
  final VoidCallback onOpenGraph;
  final ValueChanged<String> onOpenList;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final SyllabusBooksState books = ref.watch(syllabusBooksProvider);
    final DailyReviewState review = ref.watch(dailyReviewProvider);
    final VocabGoal goal = ref.watch(vocabGoalProvider);
    final int newQuota = ref.watch(
      wordReviewSettingsProvider.select(
        (WordReviewSettings s) => s.dailyNewLimit,
      ),
    );
    final List<ReviewSource> sources = ref.watch(reviewSourcesProvider);
    final DateTime now = DateTime.now();
    final ReviewPlan plan = reviewPlanForLearnerLevel(
      state: review.withLimit(newQuota.clamp(0, 100)),
      sources: sources,
      now: now,
      threshold: ref.watch(adaptiveReadingFreqThresholdProvider),
      lexicon: ref.watch(readingFrequencyLexiconProvider).asData?.value,
      activeSyllabusBookId: books.activeBookId,
    );

    final SyllabusBook? active = books.activeBook;
    final SyllabusBook? goalBook = books.bookById(goal.syllabusBookId);
    final SyllabusBook? displayBook = active ?? goalBook;
    final String? displayTitle = displayBook?.title.trim();
    final String bookLabel =
        (displayTitle != null && displayTitle.isNotEmpty)
            ? displayTitle
            : goal.label;
    final int pending = plan.remaining;
    final int completed = plan.today.reviews + plan.today.newLearned;
    final int goalTotal = pending + completed;
    final double progress =
        goalTotal <= 0 ? 0 : (completed / goalTotal).clamp(0.0, 1.0);

    int mastered = 0;
    final int totalWords = displayBook?.words.length ?? 0;
    if (displayBook != null) {
      for (final SyllabusWord w in displayBook.words) {
        if (isKnownLemma(w.word, records: review.records, now: now)) {
          mastered += 1;
        }
      }
    }
    final double bookRatio =
        totalWords <= 0 ? 0 : (mastered / totalWords).clamp(0.0, 1.0);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'AcquireEnglish',
                    style: TextStyle(
                      color: VocabTheme.accent,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.2,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '背单词',
                    style: TextStyle(
                      color: VocabTheme.textPrimary,
                      fontSize: 28,
                      fontWeight: FontWeight.w900,
                      height: 1.1,
                    ),
                  ),
                ],
              ),
            ),
            _BookPickerChip(
              label: bookLabel,
              onTap: () => context.push('/words/syllabus'),
            ),
          ],
        ),
        const SizedBox(height: 18),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
          decoration: BoxDecoration(
            color: VocabTheme.card,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: VocabTheme.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                '今日待背',
                style: TextStyle(
                  color: VocabTheme.textSecondary,
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  Text(
                    '$pending',
                    style: TextStyle(
                      color: VocabTheme.textPrimary,
                      fontSize: 48,
                      fontWeight: FontWeight.w900,
                      height: 1,
                    ),
                  ),
                  const Spacer(),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      '已完成 $completed',
                      style: TextStyle(
                        color: VocabTheme.mastered,
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 8,
                  color: VocabTheme.accent,
                  backgroundColor: VocabTheme.border,
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: FilledButton(
                  style: VocabTheme.primaryButton,
                  onPressed: () => _startMethod(
                    context,
                    ref,
                    selectedMethod,
                    displayBook,
                  ),
                  child: const Text('开始今日背单词 →'),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        Row(
          children: <Widget>[
            Text(
              '背诵方法',
              style: TextStyle(
                color: VocabTheme.textPrimary,
                fontWeight: FontWeight.w900,
                fontSize: 16,
              ),
            ),
            const Spacer(),
            Text(
              '选一种开始',
              style: TextStyle(
                color: VocabTheme.textMuted,
                fontWeight: FontWeight.w600,
                fontSize: 12,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        GridView.count(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisCount: 3,
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 1.05,
          children: <Widget>[
            for (final VocabStudyMethod m in VocabStudyMethod.values)
              _MethodTile(
                method: m,
                selected: selectedMethod == m,
                onTap: () {
                  onSelectMethod(m);
                  switch (m) {
                    case VocabStudyMethod.roots:
                      onOpenGraph();
                    case VocabStudyMethod.scenes:
                      onOpenList('scene');
                    case VocabStudyMethod.chunks:
                      onOpenList('chunk');
                    case VocabStudyMethod.sequential:
                    case VocabStudyMethod.shuffle:
                    case VocabStudyMethod.recent:
                      break;
                  }
                },
              ),
          ],
        ),
        const SizedBox(height: 18),
        Material(
          color: VocabTheme.card,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => context.push('/words/syllabus'),
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: VocabTheme.border),
              ),
              child: Row(
                children: <Widget>[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox(
                      width: 44,
                      height: 60,
                      child: displayBook == null
                          ? ColoredBox(
                              color: WordBookLibraryTheme.coverColor(goal.id),
                              child: Center(
                                child: Text(
                                  goal.label,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 11,
                                  ),
                                ),
                              ),
                            )
                          : WordBookCover(
                              title: displayBook.title,
                              coverUrl: displayBook.coverUrl,
                              width: 44,
                              height: 60,
                            ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          displayBook?.title ?? '${goal.label}核心词汇',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: VocabTheme.textPrimary,
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          totalWords == 0
                              ? '尚未下载词表 · 点此选书'
                              : '已掌握 ${_fmt(mastered)} · 进度 ${(bookRatio * 100).round()}%',
                          style: TextStyle(
                            color: VocabTheme.textSecondary,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    '换书',
                    style: TextStyle(
                      color: VocabTheme.accent,
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  static String _fmt(int n) {
    if (n < 1000) return '$n';
    final String s = n.toString();
    final StringBuffer buf = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
      buf.write(s[i]);
    }
    return buf.toString();
  }

  Future<void> _startMethod(
    BuildContext context,
    WidgetRef ref,
    VocabStudyMethod method,
    SyllabusBook? book,
  ) async {
    switch (method) {
      case VocabStudyMethod.sequential:
        if (book != null && book.id.trim().isNotEmpty) {
          await context.push(syllabusBookSessionRoute(book.id));
        } else {
          await context.push('${SGRoute.reviewSession.route}?due=1&kind=word');
        }
      case VocabStudyMethod.shuffle:
        if (book != null && book.id.trim().isNotEmpty) {
          await context.push(syllabusBookSessionRoute(book.id, shuffle: true));
        } else {
          await context.push('${SGRoute.reviewSession.route}?due=1&kind=word');
        }
      case VocabStudyMethod.roots:
        onOpenGraph();
      case VocabStudyMethod.scenes:
        onOpenList('scene');
      case VocabStudyMethod.chunks:
        onOpenList('chunk');
      case VocabStudyMethod.recent:
        await context.push('${SGRoute.reviewSession.route}?due=1&kind=word');
    }
  }
}

class _BookPickerChip extends StatelessWidget {
  const _BookPickerChip({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: VocabTheme.card,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: VocabTheme.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                Icons.menu_book_outlined,
                size: 16,
                color: VocabTheme.accent,
              ),
              const SizedBox(width: 6),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 120),
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: VocabTheme.textPrimary,
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                  ),
                ),
              ),
              const SizedBox(width: 2),
              Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 18,
                color: VocabTheme.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MethodTile extends StatelessWidget {
  const _MethodTile({
    required this.method,
    required this.selected,
    required this.onTap,
  });

  final VocabStudyMethod method;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: VocabTheme.card,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected ? VocabTheme.accent : VocabTheme.border,
              width: selected ? 1.6 : 1,
            ),
            color: selected ? VocabTheme.accentSoft : null,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Icon(
                method.icon,
                color: selected ? VocabTheme.accent : VocabTheme.textSecondary,
                size: 26,
              ),
              const SizedBox(height: 8),
              Text(
                method.label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: selected
                      ? VocabTheme.accent
                      : VocabTheme.textPrimary,
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
