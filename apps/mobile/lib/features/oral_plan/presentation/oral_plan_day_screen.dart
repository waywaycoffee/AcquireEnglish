import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../digital_human/presentation/oral_session_flow.dart';
import '../../player/domain/pronunciation_assessment.dart';
import '../../player/presentation/widgets/pronunciation_assessment_dialog.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../domain/oral_plan.dart';
import 'oral_plan_provider.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';

/// One day of the plan: 讲解 → 开口 → 发音重试 → 小测.
class OralPlanDayScreen extends ConsumerStatefulWidget {
  const OralPlanDayScreen({required this.dayIndex, super.key});

  final int dayIndex;

  @override
  ConsumerState<OralPlanDayScreen> createState() => _OralPlanDayScreenState();
}

class _OralPlanDayScreenState extends ConsumerState<OralPlanDayScreen> {
  int _quizIndex = 0;
  bool _quizWrong = false;
  bool _startingSession = false;

  static const List<String> _stepTitles = <String>['讲解', '开口', '发音', '小测'];
  static const List<String> _stepDetails = <String>[
    '看两句台词，先弄清楚它们的意思',
    '和外教聊这一天的句子，说错也没关系',
    '跟读一句，看评分卡上哪个词掉分',
    '两个填空，答完今天就算过了',
  ];

  @override
  Widget build(BuildContext context) {
    final OralPlan? plan = ref.watch(oralPlanProvider);
    OralPlanDay? day;
    if (plan != null) {
      for (final OralPlanDay candidate in plan.days) {
        if (candidate.index == widget.dayIndex) {
          day = candidate;
          break;
        }
      }
    }
    if (plan == null || day == null) {
      return Scaffold(
        backgroundColor: AppDesignTokens.softWhite,
        appBar: AppBar(
          leading: secondaryBackLeading(context),backgroundColor: Colors.transparent, elevation: 0),
        body: Center(
          child: Text(
            '这一天的计划不在了',
            style: TextStyle(color: AppDesignTokens.textSecondary),
          ),
        ),
      );
    }

    final int current = day.nextStep;
    return Scaffold(
      backgroundColor: AppDesignTokens.softWhite,
      appBar: AppBar(
        leading: secondaryBackLeading(context),
        backgroundColor: Colors.transparent,
        elevation: 0,
        foregroundColor: AppDesignTokens.textPrimary,
        title: Text(day.title),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
              children: <Widget>[
                Text(
                  '${plan.goalLabel} · ${plan.level}',
                  style: TextStyle(
                    color: AppDesignTokens.textSecondary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 14),
                for (int step = 0; step < 4; step++) ...<Widget>[
                  _StepCard(
                    index: step,
                    title: _stepTitles[step],
                    detail: _stepDetails[step],
                    done: day.doneSteps.contains(step),
                    active: step == current,
                    child: step == current || !day.doneSteps.contains(step)
                        ? _buildStepBody(context, ref, plan, day, step)
                        : null,
                  ),
                  const SizedBox(height: 10),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget? _buildStepBody(
    BuildContext context,
    WidgetRef ref,
    OralPlan plan,
    OralPlanDay day,
    int step,
  ) {
    switch (step) {
      case 0:
        return _ExplainBody(
          day: day,
          onDone: () =>
              ref.read(oralPlanProvider.notifier).markStep(day.index, 0),
        );
      case 1:
        return _SpeakBody(
          busy: _startingSession,
          onStart: () => _startSession(plan, day),
        );
      case 2:
        return _PronBody(
          day: day,
          onScored: () =>
              ref.read(oralPlanProvider.notifier).markStep(day.index, 2),
        );
      default:
        return _QuizBody(
          questions: buildOralPlanQuiz(day.sentences),
          index: _quizIndex,
          wrong: _quizWrong,
          onPick: (String option, String answer) {
            if (option == answer) {
              setState(() {
                _quizIndex += 1;
                _quizWrong = false;
              });
              if (_quizIndex >= buildOralPlanQuiz(day.sentences).length) {
                ref.read(oralPlanProvider.notifier).markStep(day.index, 3);
              }
            } else {
              setState(() => _quizWrong = true);
            }
          },
        );
    }
  }

  Future<void> _startSession(OralPlan plan, OralPlanDay day) async {
    if (_startingSession) return;
    setState(() => _startingSession = true);
    try {
      await openOralSession(
        context,
        OralSessionRequest(
          title: day.title,
          subtitle: '第${day.index + 1}天 · ${plan.goalLabel} · ${plan.level}',
          scenarioId: day.scenarioId,
          material: day.excerpt,
          hasTranscript: true,
          courseTitle: plan.goalLabel,
          duration: const Duration(minutes: 5),
        ),
      );
      if (!mounted) return;
      await ref.read(oralPlanProvider.notifier).markStep(day.index, 1);
    } finally {
      if (mounted) setState(() => _startingSession = false);
    }
  }
}

class _StepCard extends StatelessWidget {
  const _StepCard({
    required this.index,
    required this.title,
    required this.detail,
    required this.done,
    required this.active,
    this.child,
  });

  final int index;
  final String title;
  final String detail;
  final bool done;
  final bool active;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: active ? AppDesignTokens.brandGreen : AppDesignTokens.borderGray,
          width: active ? 1.6 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 26,
                height: 26,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: done
                      ? AppDesignTokens.brandGreen
                      : (active
                            ? AppDesignTokens.brandGreen.withValues(alpha: 0.16)
                            : AppDesignTokens.softWhite),
                  shape: BoxShape.circle,
                ),
                child: done
                    ? Icon(
                        Icons.check_rounded,
                        size: 16,
                        color: AppDesignTokens.onAccent,
                      )
                    : Text(
                        '${index + 1}',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: active
                              ? AppDesignTokens.brandGreenDark
                              : AppDesignTokens.textSecondary,
                        ),
                      ),
              ),
              const SizedBox(width: 10),
              Text(
                title,
                style: TextStyle(
                  color: AppDesignTokens.textPrimary,
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.only(left: 36),
            child: Text(
              detail,
              style: TextStyle(
                color: AppDesignTokens.textSecondary,
                fontSize: 12.5,
                height: 1.4,
              ),
            ),
          ),
          if (child != null) ...<Widget>[
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.only(left: 36),
              child: child,
            ),
          ],
        ],
      ),
    );
  }
}

class _ExplainBody extends StatelessWidget {
  const _ExplainBody({required this.day, required this.onDone});

  final OralPlanDay day;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (final OralPlanSentence sentence in day.sentences)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppDesignTokens.softWhite,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  sentence.en,
                  style: TextStyle(
                    color: AppDesignTokens.textPrimary,
                    fontSize: 15,
                    height: 1.4,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  sentence.zh,
                  style: TextStyle(
                    color: AppDesignTokens.textSecondary,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 4),
        OutlinedButton(
          onPressed: onDone,
          child: const Text('看懂了，去开口'),
        ),
      ],
    );
  }
}

class _SpeakBody extends StatelessWidget {
  const _SpeakBody({required this.busy, required this.onStart});

  final bool busy;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: AppDesignTokens.brandGreen,
            foregroundColor: AppDesignTokens.onAccent,
            minimumSize: const Size.fromHeight(46),
          ),
          onPressed: busy ? null : onStart,
          child: Text(busy ? '正在打开…' : '开始 5 分钟开口'),
        ),
      ],
    );
  }
}

class _PronBody extends StatefulWidget {
  const _PronBody({required this.day, required this.onScored});

  final OralPlanDay day;
  final VoidCallback onScored;

  @override
  State<_PronBody> createState() => _PronBodyState();
}

class _PronBodyState extends State<_PronBody> {
  final Set<int> _scored = <int>{};

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (int i = 0; i < widget.day.sentences.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: OutlinedButton(
              onPressed: () async {
                final PronunciationAssessmentResult? result =
                    await showPronunciationAssessmentDialog(
                      context,
                      target: PronunciationAssessmentTarget.wordOnly(
                        widget.day.sentences[i].en,
                      ),
                      autoCloseOnScore: true,
                    );
                if (result == null || !mounted) return;
                setState(() => _scored.add(i));
                if (_scored.length >= widget.day.sentences.length) {
                  widget.onScored();
                }
              },
              child: Text(
                _scored.contains(i)
                    ? '再跟读一次 · 已评分'
                    : '跟读第 ${i + 1} 句',
              ),
            ),
          ),
        Text(
          '一句只评一次就够，不必追求满分。',
          style: TextStyle(
            color: AppDesignTokens.textSecondary,
            fontSize: 12,
          ),
        ),
      ],
    );
  }
}

class _QuizBody extends StatelessWidget {
  const _QuizBody({
    required this.questions,
    required this.index,
    required this.wrong,
    required this.onPick,
  });

  final List<OralPlanQuizQuestion> questions;
  final int index;
  final bool wrong;
  final void Function(String option, String answer) onPick;

  @override
  Widget build(BuildContext context) {
    if (questions.isEmpty) {
      return Text(
        '这一天的句子太短，没有可出题的空。',
        style: TextStyle(color: AppDesignTokens.textSecondary, fontSize: 13),
      );
    }
    if (index >= questions.length) {
      return Row(
        children: <Widget>[
          Icon(
            Icons.check_circle_rounded,
            color: AppDesignTokens.brandGreenDark,
            size: 18,
          ),
          const SizedBox(width: 8),
          Text(
            '小测完成，今天练完了',
            style: TextStyle(
              color: AppDesignTokens.textPrimary,
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      );
    }
    final OralPlanQuizQuestion question = questions[index];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          '${index + 1}/${questions.length}',
          style: TextStyle(
            color: AppDesignTokens.textSecondary,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          question.prompt,
          style: TextStyle(
            color: AppDesignTokens.textPrimary,
            fontSize: 15,
            height: 1.5,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            for (final String option in question.options)
              OutlinedButton(
                onPressed: () => onPick(option, question.answer),
                child: Text(option),
              ),
          ],
        ),
        if (wrong) ...<Widget>[
          const SizedBox(height: 8),
          Text(
            '不对，再看一眼原句：${question.sentenceEn}',
            style: TextStyle(
              color: AppDesignTokens.dangerText,
              fontSize: 12.5,
              height: 1.4,
            ),
          ),
        ],
      ],
    );
  }
}