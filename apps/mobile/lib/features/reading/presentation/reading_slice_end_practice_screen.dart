import '../../learner_model/domain/learner_skill_profile.dart';
import '../../learner_model/presentation/learner_skill_profile_provider.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../authentication/presentation/auth_session.dart';
import '../../daily_path/domain/course_plan.dart';
import '../../daily_path/domain/reading_course_splitter.dart';
import '../../navigation/presentation/navigation_destination.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';
import '../../sync/data/acquire_api_client.dart';
import '../data/reading_slice_store.dart';
import '../domain/reading_doc.dart';
import '../domain/reading_series_slice.dart';
import '../domain/reading_slice_splitter.dart';
import 'reading_library_provider.dart';
import 'reading_page_quiz.dart';

/// How the end-practice screen was left.
enum ReadingSlicePracticeOutcome {
  /// 今日阅读结束 → leave the reader.
  done,

  /// 「再读一片」→ open the next slice right away.
  nextSlice,
}

const int kReadingSliceQuizCount = 3;

/// Pick [count] items, preferring main idea → detail → vocabulary.
List<CourseQuizItem> pickSliceQuizItems(
  List<CourseQuizItem> pool, {
  int count = kReadingSliceQuizCount,
}) {
  final List<CourseQuizItem> usable = pool
      .where((CourseQuizItem q) => q.options.length >= 2 && q.stem.trim().isNotEmpty)
      .toList(growable: false);
  final List<CourseQuizItem> out = <CourseQuizItem>[];
  for (final String type in const <String>[
    'main_idea',
    'detail',
    'vocabulary',
  ]) {
    for (final CourseQuizItem q in usable) {
      if (q.type == type && !out.contains(q)) {
        out.add(q);
        break;
      }
    }
  }
  for (final CourseQuizItem q in usable) {
    if (out.length >= count) break;
    if (!out.contains(q)) out.add(q);
  }
  return out.take(count).toList(growable: false);
}

/// Evenly sample up to [limit] sentences across the slice (not only the start).
List<String> sampleSliceSentences(String text, {int limit = 30}) {
  final List<String> all = splitReadingSentences(text)
      .map((String s) => s.trim())
      .where((String s) => s.isNotEmpty)
      .toList(growable: false);
  if (all.length <= limit) return all;
  final double step = all.length / limit;
  return <String>[for (int i = 0; i < limit; i++) all[(i * step).floor()]];
}

/// Mock 16 · 片尾练习: 本片完成 N/M + 3 道题 + 提交并结束今日阅读.
class ReadingSliceEndPracticeScreen extends ConsumerStatefulWidget {
  const ReadingSliceEndPracticeScreen({
    required this.docId,
    required this.sliceIndex,
    super.key,
  });

  final String docId;

  /// 0-based.
  final int sliceIndex;

  @override
  ConsumerState<ReadingSliceEndPracticeScreen> createState() =>
      _ReadingSliceEndPracticeScreenState();
}

class _ReadingSliceEndPracticeScreenState
    extends ConsumerState<ReadingSliceEndPracticeScreen> {
  List<CourseQuizItem> _quiz = const <CourseQuizItem>[];
  List<int?> _answers = const <int?>[];
  bool _loading = true;
  bool _fromFallback = false;
  bool _submitting = false;
  ReadingSliceFinishResult? _result;
  int _correct = 0;

  ReadingDoc? get _doc => ref.read(readingLibraryProvider).docById(widget.docId);

  ReadingSeriesSlice? get _slice {
    final ReadingDoc? doc = _doc;
    if (doc == null) return null;
    final List<ReadingSeriesSlice> slices = readingSeriesSlicesFor(doc);
    if (widget.sliceIndex < 0 || widget.sliceIndex >= slices.length) return null;
    return slices[widget.sliceIndex];
  }

  @override
  void initState() {
    super.initState();
    unawaited(_loadQuiz());
  }

  Future<void> _loadQuiz() async {
    final ReadingSeriesSlice? slice = _slice;
    if (slice == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    final List<String> sentences = sampleSliceSentences(slice.plainText);
    List<CourseQuizItem> picked = const <CourseQuizItem>[];
    bool fallback = false;
    if (ref.read(authSessionProvider).isLoggedIn && sentences.length >= 2) {
      try {
        final List<Map<String, dynamic>> raw = await ref
            .read(acquireApiClientProvider)
            .generateReadingQuiz(sentences: sentences);
        picked = pickSliceQuizItems(
          raw
              .map(CourseQuizItem.fromJson)
              .where((CourseQuizItem q) => q.options.length == 4)
              .toList(growable: false),
        );
      } catch (_) {
        picked = const <CourseQuizItem>[];
      }
    }
    if (picked.length < kReadingSliceQuizCount) {
      final List<CourseQuizItem> local = pickSliceQuizItems(
        buildReadingPageQuizFallback(sentences: sentences),
      );
      if (picked.isEmpty && local.isNotEmpty) fallback = true;
      for (final CourseQuizItem q in local) {
        if (picked.length >= kReadingSliceQuizCount) break;
        if (!picked.any((CourseQuizItem p) => p.stem == q.stem)) {
          picked = <CourseQuizItem>[...picked, q];
        }
      }
    }
    if (!mounted) return;
    setState(() {
      _quiz = picked;
      _answers = List<int?>.filled(picked.length, null);
      _fromFallback = fallback;
      _loading = false;
    });
  }

  int get _unanswered => _answers.where((int? a) => a == null).length;

  Future<void> _submit() async {
    final ReadingDoc? doc = _doc;
    final ReadingSeriesSlice? slice = _slice;
    if (doc == null || slice == null || _submitting) return;
    if (_unanswered > 0) {
      final bool skip = await _confirmSkip();
      if (!skip || !mounted) return;
      await _finish(doc, slice, skipped: true);
      return;
    }
    await _finish(doc, slice, skipped: false);
  }

  /// 强引导: nudge to finish the quiz, but allow a soft skip.
  Future<bool> _confirmSkip() async {
    final bool? skip = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        backgroundColor: AppDesignTokens.appWhite,
        title: Text(
          '还有 $_unanswered 题没做',
          style: TextStyle(
            color: AppDesignTokens.textPrimary,
            fontWeight: FontWeight.w800,
          ),
        ),
        content: Text(
          '做完 3 道小题能把这一片记得更牢。也可以先跳过，今日阅读词数照常记账。',
          style: TextStyle(color: AppDesignTokens.textSecondary, height: 1.4),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(
              '继续做题',
              style: TextStyle(color: AppDesignTokens.navAccent),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(
              '跳过并结束',
              style: TextStyle(color: AppDesignTokens.textSecondary),
            ),
          ),
        ],
      ),
    );
    return skip ?? false;
  }

  Future<void> _finish(
    ReadingDoc doc,
    ReadingSeriesSlice slice, {
    required bool skipped,
  }) async {
    setState(() => _submitting = true);
    int correct = 0;
    if (!skipped) {
      for (int i = 0; i < _quiz.length; i++) {
        if (_answers[i] == _quiz[i].answer) correct++;
      }
    }
    try {
      final ReadingSliceFinishResult result = await ref
          .read(readingSliceProvider.notifier)
          .finishSlice(
            doc: doc,
            slice: slice,
            correct: skipped ? null : correct,
            questions: skipped || _quiz.isEmpty ? null : _quiz.length,
          );
      if (!mounted) return;
      final band = tryParseLearnerBand(doc.level);
      if (!skipped && !_fromFallback && _quiz.isNotEmpty && band != null) {
        unawaited(ref.read(learnerSkillProfileProvider.notifier).recordProbe(
          skill: LearnerSkill.reading, itemId: 'reading:${widget.docId}:${widget.sliceIndex}',
          correct: correct * 3 >= _quiz.length * 2, band: band,
        ));
      }
      if (skipped || _quiz.isEmpty) {
        // Skipped practice still credits the quota; nothing to review.
        setState(() {
          _result = result;
          _correct = 0;
          _submitting = false;
        });
        _leave(ReadingSlicePracticeOutcome.done);
        return;
      }
      setState(() {
        _result = result;
        _correct = correct;
        _submitting = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('保存进度失败，请稍后重试')),
      );
    }
  }

  void _leave(ReadingSlicePracticeOutcome outcome) {
    if (!mounted) return;
    context.pop(outcome);
  }

  void _redo() {
    setState(() {
      _answers = List<int?>.filled(_quiz.length, null);
      _result = null;
      _correct = 0;
    });
  }

  Future<void> _readAnother(ReadingSeriesSlice slice) async {
    final bool ok = await ref
        .read(readingSliceProvider.notifier)
        .grantFreeExtra(slice.seriesId);
    if (!mounted) return;
    if (ok) {
      _leave(ReadingSlicePracticeOutcome.nextSlice);
      return;
    }
    await showReadingSliceExtraVipSheet(context);
  }

  @override
  Widget build(BuildContext context) {
    final ReadingDoc? doc = ref.watch(readingLibraryProvider).docById(widget.docId);
    final ReadingSeriesSlice? slice = doc == null ? null : _slice;
    if (doc == null || slice == null) {
      return PadScaffold(
        currentDestination: AppNavDestination.reading,
        showNavigation: false,
        showContinueLearning: false,
        topBar: PadTopBar(
          title: '本片完成',
          leading: PadBackButton(onPressed: () => context.pop()),
        ),
        body: Center(
          child: Text(
            '找不到这一片',
            style: TextStyle(color: AppDesignTokens.textSecondary),
          ),
        ),
      );
    }

    final bool reviewing = _result != null;

    return PadScaffold(
      currentDestination: AppNavDestination.reading,
      showNavigation: false,
      showContinueLearning: false,
      topBar: PadTopBar(
        title: '片尾练习',
        description: doc.displayTitle,
        leading: PadBackButton(onPressed: () => context.pop()),
        trailing: const SizedBox.shrink(),
      ),
      body: Column(
        children: <Widget>[
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              children: <Widget>[
                _Header(slice: slice),
                const SizedBox(height: 16),
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 48),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_quiz.isEmpty)
                  _EmptyPractice(slice: slice)
                else
                  _QuizCard(
                    quiz: _quiz,
                    answers: _answers,
                    revealed: reviewing,
                    fromFallback: _fromFallback,
                    onPick: (int q, int option) {
                      if (reviewing) return;
                      setState(() {
                        final List<int?> next = List<int?>.of(_answers);
                        next[q] = option;
                        _answers = next;
                      });
                    },
                  ),
                if (reviewing && _quiz.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 16),
                  _ResultPanel(
                    correct: _correct,
                    total: _quiz.length,
                    slice: slice,
                    result: _result!,
                    onRedo: _redo,
                    onEnd: () => _leave(ReadingSlicePracticeOutcome.done),
                    onAnother: slice.isLast || _result!.seriesFinished
                        ? null
                        : () => unawaited(_readAnother(slice)),
                  ),
                ],
              ],
            ),
          ),
          if (!reviewing)
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
                child: SizedBox(
                  width: double.infinity,
                  height: 54,
                  child: FilledButton(
                    key: const Key('reading-slice-submit'),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppDesignTokens.navAccent,
                      foregroundColor: AppDesignTokens.onAccent,
                      disabledBackgroundColor:
                          AppDesignTokens.navAccent.withValues(alpha: 0.4),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: _loading || _submitting ? null : _submit,
                    child: _submitting
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(
                            '提交并结束今日阅读',
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: AppDesignTokens.onAccent,
                            ),
                          ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.slice});

  final ReadingSeriesSlice slice;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text.rich(
          TextSpan(
            children: <InlineSpan>[
              TextSpan(
                text: '本片完成 · ',
                style: TextStyle(color: AppDesignTokens.textPrimary),
              ),
              TextSpan(
                text: slice.fraction,
                style: TextStyle(color: AppDesignTokens.navAccent),
              ),
            ],
          ),
          style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 6),
        Text(
          '恭喜！你已完成本次阅读片段。',
          style: TextStyle(
            color: AppDesignTokens.textSecondary,
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        Container(
          width: 52,
          height: 3,
          decoration: BoxDecoration(
            color: AppDesignTokens.navAccent,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
      ],
    );
  }
}

class _QuizCard extends StatelessWidget {
  const _QuizCard({
    required this.quiz,
    required this.answers,
    required this.revealed,
    required this.fromFallback,
    required this.onPick,
  });

  final List<CourseQuizItem> quiz;
  final List<int?> answers;
  final bool revealed;
  final bool fromFallback;
  final void Function(int question, int option) onPick;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppDesignTokens.borderGray),
        boxShadow: AppDesignTokens.toyCardShadow,
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  width: 14,
                  height: 3,
                  color: AppDesignTokens.navAccent,
                ),
                const SizedBox(width: 8),
                Text(
                  '今日练习',
                  style: TextStyle(
                    color: AppDesignTokens.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    fromFallback ? '基于本片原文出题' : '回答以下问题，巩固理解。',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AppDesignTokens.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
            Divider(height: 24, color: AppDesignTokens.borderGray),
            for (int q = 0; q < quiz.length; q++) ...<Widget>[
              if (q > 0) Divider(height: 24, color: AppDesignTokens.borderGray),
              _QuestionBlock(
                number: q + 1,
                item: quiz[q],
                selected: answers[q],
                revealed: revealed,
                onPick: (int option) => onPick(q, option),
              ),
            ],
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

class _QuestionBlock extends StatelessWidget {
  const _QuestionBlock({
    required this.number,
    required this.item,
    required this.selected,
    required this.revealed,
    required this.onPick,
  });

  final int number;
  final CourseQuizItem item;
  final int? selected;
  final bool revealed;
  final ValueChanged<int> onPick;

  static const List<String> _letters = <String>['A', 'B', 'C', 'D', 'E'];

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Container(
              width: 24,
              height: 24,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppDesignTokens.navAccent,
                shape: BoxShape.circle,
              ),
              child: Text(
                '$number',
                style: const TextStyle(
                  color: AppDesignTokens.onAccent,
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                item.stem,
                style: TextStyle(
                  color: AppDesignTokens.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  height: 1.35,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        for (int i = 0; i < item.options.length; i++)
          _OptionRow(
            label: '${_letters[i % _letters.length]}. ${item.options[i]}',
            selected: selected == i,
            state: !revealed
                ? _OptionState.idle
                : i == item.answer
                    ? _OptionState.correct
                    : (selected == i ? _OptionState.wrong : _OptionState.idle),
            onTap: () => onPick(i),
          ),
        if (revealed && (item.explanation ?? '').trim().isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(left: 34, top: 2, bottom: 4),
            child: Text(
              item.explanation!.trim(),
              style: TextStyle(
                color: AppDesignTokens.textSecondary,
                fontSize: 12,
                height: 1.35,
              ),
            ),
          ),
      ],
    );
  }
}

enum _OptionState { idle, correct, wrong }

class _OptionRow extends StatelessWidget {
  const _OptionRow({
    required this.label,
    required this.selected,
    required this.state,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final _OptionState state;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Color ring = switch (state) {
      _OptionState.correct => AppDesignTokens.brandTeal,
      _OptionState.wrong => AppDesignTokens.dangerText,
      _OptionState.idle =>
        selected ? AppDesignTokens.navAccent : AppDesignTokens.textSecondary,
    };
    final Color? fill = switch (state) {
      _OptionState.correct => AppDesignTokens.successSoft,
      _OptionState.wrong => AppDesignTokens.dangerSoft,
      _OptionState.idle => selected ? AppDesignTokens.navAccentSoft : null,
    };
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 2),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: <Widget>[
            Container(
              width: 20,
              height: 20,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: ring, width: 1.6),
              ),
              child: selected || state == _OptionState.correct
                  ? Center(
                      child: Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: ring,
                          shape: BoxShape.circle,
                        ),
                      ),
                    )
                  : null,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  color: AppDesignTokens.textPrimary,
                  fontSize: 14,
                  height: 1.3,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyPractice extends StatelessWidget {
  const _EmptyPractice({required this.slice});

  final ReadingSeriesSlice slice;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppDesignTokens.borderGray),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Text(
          '这一片比较短，暂时出不了练习题。点下面的按钮结束今日阅读，'
          '${slice.wordCount} 词会计入今日配额。',
          style: TextStyle(
            color: AppDesignTokens.textSecondary,
            height: 1.45,
          ),
        ),
      ),
    );
  }
}

class _ResultPanel extends StatelessWidget {
  const _ResultPanel({
    required this.correct,
    required this.total,
    required this.slice,
    required this.result,
    required this.onRedo,
    required this.onEnd,
    required this.onAnother,
  });

  final int correct;
  final int total;
  final ReadingSeriesSlice slice;
  final ReadingSliceFinishResult result;
  final VoidCallback onRedo;
  final VoidCallback onEnd;
  final VoidCallback? onAnother;

  @override
  Widget build(BuildContext context) {
    final bool passed = result.passed;
    final String headline = passed
        ? '答对 $correct/$total · 达标'
        : '答对 $correct/$total · 再巩固一下？';
    final String next = result.seriesFinished
        ? '全书读完了，恭喜！'
        : '明天继续第 ${slice.number + 1} 片';
    return DecoratedBox(
      decoration: BoxDecoration(
        color: passed ? AppDesignTokens.successSoft : AppDesignTokens.navAccentSoft,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              headline,
              key: const Key('reading-slice-result'),
              style: TextStyle(
                color: AppDesignTokens.textPrimary,
                fontSize: 17,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              result.creditedWords > 0
                  ? '已计入今日阅读 ${result.creditedWords} 词 · $next'
                  : next,
              style: TextStyle(
                color: AppDesignTokens.textSecondary,
                fontSize: 13,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: <Widget>[
                if (!passed)
                  Expanded(
                    child: OutlinedButton(
                      onPressed: onRedo,
                      child: const Text('重做练习'),
                    ),
                  ),
                if (passed && onAnother != null)
                  Expanded(
                    child: OutlinedButton(
                      key: const Key('reading-slice-another'),
                      onPressed: onAnother,
                      child: const Text('再读一片'),
                    ),
                  ),
                if (!passed || onAnother != null) const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppDesignTokens.navAccent,
                      foregroundColor: AppDesignTokens.onAccent,
                    ),
                    onPressed: onEnd,
                    child: const Text('结束今日阅读'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Soft VIP CTA once today's free「再读一片」is used up.
/// Membership gating is a stub for v1 — the sheet only points at the plans.
Future<void> showReadingSliceExtraVipSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: AppDesignTokens.appWhite,
    showDragHandle: true,
    builder: (BuildContext sheetContext) => SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              '今天的免费加读用完了',
              style: TextStyle(
                color: AppDesignTokens.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '每天可免费多读 1 片。想无限加读，可以开通会员；也可以明天继续下一片，进度不会丢。',
              style: TextStyle(
                color: AppDesignTokens.textSecondary,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: <Widget>[
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(sheetContext).pop(),
                    child: const Text('明天继续'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppDesignTokens.navAccent,
                      foregroundColor: AppDesignTokens.onAccent,
                    ),
                    onPressed: () {
                      Navigator.of(sheetContext).pop();
                      context.push('/membership');
                    },
                    child: const Text('了解会员'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}
