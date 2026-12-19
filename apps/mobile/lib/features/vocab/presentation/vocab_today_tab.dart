import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../router/app_router.dart';
import '../../flashcards/domain/flashcard_models.dart';
import '../../flashcards/flashcards_providers.dart';
import '../../daily_review/domain/daily_review.dart';
import '../../daily_review/domain/vocab_unified_queue.dart';
import '../../daily_review/presentation/daily_review_provider.dart';
import '../../daily_review/presentation/syllabus_overlap_dialog.dart';
import '../../reading/data/reading_gloss.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../words/domain/syllabus_book.dart';
import '../../words/domain/word_review_settings.dart';
import '../../words/presentation/learner_level_provider.dart';
import '../../words/presentation/syllabus_books_provider.dart';
import '../../words/presentation/word_book_cover.dart';
import '../../words/presentation/word_book_library_theme.dart';
import '../../words/presentation/word_review_settings_provider.dart';
import '../../word_guard/presentation/pet_companion.dart';
import '../../line_lesson/pattern_practice_screen.dart';
import '../data/vocab_goal_store.dart';
import '../domain/vocab_goal.dart';
import 'vocab_theme.dart';

/// Presets for daily new-word quota (matches word review settings sheet).
const List<int> kVocabDailyNewPresets = <int>[
  0,
  5,
  10,
  20,
  30,
  50,
  75,
  100,
  125,
  150,
];

/// Persist daily new-word quota to settings + FSRS review state.
Future<void> applyVocabDailyNewLimit(
  ProviderContainer container,
  int newLimit,
) async {
  final int clamped = newLimit.clamp(0, 150);
  final WordReviewSettings settings =
      container.read(wordReviewSettingsProvider);
  await container
      .read(wordReviewSettingsProvider.notifier)
      .update(settings.copyWith(dailyNewLimit: clamped));
  if (container.read(dailyReviewProvider).dailyNewLimit != clamped) {
    await container
        .read(dailyReviewProvider.notifier)
        .setDailyNewLimit(clamped);
  }
}

Future<void> showVocabDailyNewLimitSheet(
  BuildContext context, {
  required int currentLimit,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: AppDesignTokens.appWhite,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (BuildContext sheetContext) {
      return SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                '每日新学数量',
                style: TextStyle(
                  color: AppDesignTokens.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '点选即生效。设为「暂停新学」时只复习已学内容。',
                style: TextStyle(
                  color: AppDesignTokens.textSecondary,
                  fontSize: 13,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  for (final int n in kVocabDailyNewPresets)
                    ChoiceChip(
                      key: Key('vocab-daily-new-preset-$n'),
                      label: Text(n == 0 ? '暂停新学' : '$n 词'),
                      selected: currentLimit == n,
                      onSelected: (_) async {
                        await applyVocabDailyNewLimit(
                          ProviderScope.containerOf(sheetContext),
                          n,
                        );
                        if (sheetContext.mounted) {
                          Navigator.pop(sheetContext);
                        }
                      },
                      selectedColor: AppDesignTokens.brandGreen,
                      labelStyle: TextStyle(
                        color: currentLimit == n
                            ? Colors.black
                            : AppDesignTokens.textPrimary,
                        fontWeight: FontWeight.w800,
                      ),
                      backgroundColor: AppDesignTokens.softWhite,
                      side: BorderSide(color: AppDesignTokens.borderGray),
                    ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}

enum VocabStudyMethod {
  sequential,
  roots,
  scenes,
  chunks,
  recent,
}

extension VocabStudyMethodX on VocabStudyMethod {
  String get label => switch (this) {
        VocabStudyMethod.sequential => '按顺序背',
        VocabStudyMethod.roots => '词根词缀',
        VocabStudyMethod.scenes => '场景分类',
        VocabStudyMethod.chunks => '语块背诵',
        VocabStudyMethod.recent => '近期遇到',
      };

  IconData get icon => switch (this) {
        VocabStudyMethod.sequential => Icons.format_list_numbered_rounded,
        VocabStudyMethod.roots => Icons.hub_outlined,
        VocabStudyMethod.scenes => Icons.place_outlined,
        VocabStudyMethod.chunks => Icons.chat_bubble_outline_rounded,
        VocabStudyMethod.recent => Icons.schedule_rounded,
      };
}

/// 01 今日背单词 — book picker · progress · CTA · five methods.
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
        const SizedBox(height: 10),
        Material(
          color: Theme.of(context).colorScheme.secondaryContainer,
          borderRadius: BorderRadius.circular(16),
          child: ListTile(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            textColor: Theme.of(context).colorScheme.onSecondaryContainer,
            iconColor: Theme.of(context).colorScheme.onSecondaryContainer,
            leading: const Icon(Icons.route_rounded),
            title: const Text('语法闯关', style: TextStyle(fontWeight: FontWeight.w800)),
            subtitle: const Text('学一招 · 做挑战 · 赢星星'),
            trailing: const Icon(Icons.play_circle_fill_rounded),
            onTap: () => context.push('/grammar'),
          ),
        ),
        const SizedBox(height: 10),
        Material(
          color: Theme.of(context).colorScheme.secondaryContainer,
          borderRadius: BorderRadius.circular(16),
          child: ListTile(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            textColor: Theme.of(context).colorScheme.onSecondaryContainer,
            iconColor: Theme.of(context).colorScheme.onSecondaryContainer,
            leading: const Icon(Icons.highlight_alt_rounded),
            title: const Text('关键句型', style: TextStyle(fontWeight: FontWeight.w800)),
            subtitle: const Text('对上就高亮，讲转换方法并做一题'),
            trailing: const Icon(Icons.play_circle_fill_rounded),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const PatternPracticeScreen(),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        const VocabSceneEntries(),
        const SizedBox(height: 10),
        PetCompanionHint(
          motion: DoorPetMotion.study,
          mood: pending > 0
              ? PetCompanionMood.waiting
              : PetCompanionMood.cheer,
          word: bookLabel,
        ),
        const SizedBox(height: 10),
        const _FlashcardEntryCard(),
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
              const SizedBox(height: 14),
              _DailyNewLimitRow(
                dailyNewLimit: newQuota,
                onTap: () => showVocabDailyNewLimitSheet(
                  context,
                  currentLimit: newQuota,
                ),
              ),
              const SizedBox(height: 14),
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
          if (ref.read(syllabusBooksProvider).activeBookId == book.id) {
            await context.push(syllabusBookSessionRoute(book.id));
          } else {
            await startSyllabusBookSession(ref, context, book, promptForGenre: false);
          }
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

class _DailyNewLimitRow extends StatelessWidget {
  const _DailyNewLimitRow({
    required this.dailyNewLimit,
    required this.onTap,
  });

  final int dailyNewLimit;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final String valueLabel =
        dailyNewLimit <= 0 ? '暂停新学' : '每天 $dailyNewLimit 词';
    return Material(
      color: VocabTheme.accentSoft,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        key: const Key('vocab-daily-new-limit'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: <Widget>[
              Icon(
                Icons.flag_outlined,
                size: 18,
                color: VocabTheme.accent,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '每日新学',
                  style: TextStyle(
                    color: VocabTheme.textPrimary,
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                  ),
                ),
              ),
              Text(
                valueLabel,
                style: TextStyle(
                  color: VocabTheme.accent,
                  fontWeight: FontWeight.w900,
                  fontSize: 13,
                ),
              ),
              const SizedBox(width: 2),
              Icon(
                Icons.edit_outlined,
                size: 16,
                color: VocabTheme.accent,
              ),
            ],
          ),
        ),
      ),
    );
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

/// 背单词 → 单词闪卡：各模块收藏的词在这里统一成卡。
class _FlashcardEntryCard extends ConsumerWidget {
  const _FlashcardEntryCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final int pool = ref.watch(flashcardPoolProvider).count;
    final int pending =
        ref
            .watch(flashcardLibraryProvider)
            .asData
            ?.value
            .where((FlashcardCard card) => !card.translated)
            .length ??
        0;
    final AsyncValue<FlashcardQuota> quota = ref.watch(flashcardQuotaProvider);
    final FlashcardQuota? q = quota.asData?.value;
    final String quotaText = q == null
        ? '词袋 $pool 词'
        : '词袋 $pool 词 · 还可抽 ${q.left} 张';
    final String tail = pending > 0 ? '$pending 张待翻译 · $quotaText' : quotaText;
    return Material(
      color: VocabTheme.card,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        key: const Key('vocab-flashcard-entry'),
        borderRadius: BorderRadius.circular(18),
        onTap: () => context.push(
          pending > 0 ? '/words/flashcards?tab=1' : '/words/flashcards',
        ),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: VocabTheme.border),
          ),
          child: Row(
            children: <Widget>[
              Container(
                width: 38,
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: VocabTheme.accentSoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.style_outlined,
                  size: 20,
                  color: VocabTheme.accent,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '单词闪卡',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w900,
                        color: VocabTheme.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      tail,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: VocabTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                pending > 0 ? '去翻译' : (pool >= 3 ? '去抽卡' : '去攒词'),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w900,
                  color: VocabTheme.accent,
                ),
              ),
              Icon(Icons.chevron_right, size: 18, color: VocabTheme.textMuted),
            ],
          ),
        ),
      ),
    );
  }
}

class VocabSceneEntries extends StatelessWidget {
  const VocabSceneEntries({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    Widget entry(
      String title,
      String hint,
      IconData icon,
      String path,
      Color bg,
      Color fg,
    ) {
      return Expanded(
        child: Material(
          color: bg,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => context.push(path),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(icon, color: fg),
                      const Spacer(),
                      Icon(Icons.chevron_right, color: fg, size: 18),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    title,
                    style: TextStyle(
                      color: fg,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(hint, style: TextStyle(color: fg, fontSize: 12)),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        entry(
          'AI 漫剧',
          '读中英小说记单词',
          Icons.auto_stories_rounded,
          '/serial-manga',
          colors.primaryContainer,
          colors.onPrimaryContainer,
        ),
        const SizedBox(width: 10),
        entry(
          '拍照识物',
          '拍实物，听音找物',
          Icons.photo_camera_rounded,
          '/ai-tutor/photo',
          colors.tertiaryContainer,
          colors.onTertiaryContainer,
        ),
      ],
    );
  }
}
