import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../onboarding/presentation/onboarding_provider.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../domain/oral_plan.dart';
import 'oral_plan_day_screen.dart';
import 'oral_plan_provider.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';

/// 本周口语：one short intake, then a local seven-day plan.
class OralPlanScreen extends ConsumerWidget {
  const OralPlanScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final OralPlan? plan = ref.watch(oralPlanProvider);
    return Scaffold(
      backgroundColor: AppDesignTokens.softWhite,
      appBar: AppBar(
        leading: secondaryBackLeading(context),
        backgroundColor: Colors.transparent,
        elevation: 0,
        foregroundColor: AppDesignTokens.textPrimary,
        title: const Text('本周口语'),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: plan == null
                ? const _OralPlanIntake()
                : _OralPlanWeek(plan: plan),
          ),
        ),
      ),
    );
  }
}

class _OralPlanIntake extends ConsumerStatefulWidget {
  const _OralPlanIntake();

  @override
  ConsumerState<_OralPlanIntake> createState() => _OralPlanIntakeState();
}

class _OralPlanIntakeState extends ConsumerState<_OralPlanIntake> {
  String? _goalId;

  @override
  void initState() {
    super.initState();
    // Default to the interest the learner picked at onboarding, when it maps
    // onto a goal we have material for.
    String picked = 'daily';
    for (final String id in ref.read(onboardingProvider).interestIds) {
      if (kOralPlanGoals.any((OralPlanGoal g) => g.id == id)) {
        picked = id;
        break;
      }
    }
    _goalId = picked;
  }

  @override
  Widget build(BuildContext context) {
    final String level = ref.watch(onboardingProvider).resolvedLevel;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
      children: <Widget>[
        Text(
          '七天，一天四步',
          style: TextStyle(
            color: AppDesignTokens.textPrimary,
            fontSize: 24,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '先选这周想聊的题材。每天两步台词、一次开口、一次发音、一个小测，'
          '都在这台手机上，不用联网也能看。',
          style: TextStyle(
            color: AppDesignTokens.textSecondary,
            fontSize: 14,
            height: 1.5,
          ),
        ),
        const SizedBox(height: 18),
        for (final OralPlanGoal goal in kOralPlanGoals)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _GoalTile(
              label: goal.label,
              detail: goal.days.first[0],
              selected: _goalId == goal.id,
              onTap: () => setState(() => _goalId = goal.id),
            ),
          ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppDesignTokens.appWhite,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppDesignTokens.borderGray),
          ),
          child: Row(
            children: <Widget>[
              Icon(
                Icons.straighten_rounded,
                size: 18,
                color: AppDesignTokens.textSecondary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '难度按你的水平（$level）来，随时可以重来一份',
                  style: TextStyle(
                    color: AppDesignTokens.textSecondary,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: AppDesignTokens.brandGreen,
            foregroundColor: AppDesignTokens.onAccent,
            minimumSize: const Size.fromHeight(52),
          ),
          onPressed: _goalId == null
              ? null
              : () async {
                  await ref
                      .read(oralPlanProvider.notifier)
                      .create(goalId: _goalId!, level: level);
                },
          child: const Text(
            '生成本周计划',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
        ),
      ],
    );
  }
}

class _GoalTile extends StatelessWidget {
  const _GoalTile({
    required this.label,
    required this.detail,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String detail;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Color border = selected
        ? AppDesignTokens.brandGreen
        : AppDesignTokens.borderGray;
    return Material(
      color: AppDesignTokens.appWhite,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: border, width: selected ? 1.6 : 1),
          ),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      label,
                      style: TextStyle(
                        color: AppDesignTokens.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '第一天：$detail',
                      style: TextStyle(
                        color: AppDesignTokens.textSecondary,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                selected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_unchecked_rounded,
                color: selected
                    ? AppDesignTokens.brandGreen
                    : AppDesignTokens.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OralPlanWeek extends ConsumerWidget {
  const _OralPlanWeek({required this.plan});

  final OralPlan plan;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final OralPlanDay today = plan.today;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
      children: <Widget>[
        Text(
          '${plan.goalLabel} · ${plan.level}',
          style: TextStyle(
            color: AppDesignTokens.textSecondary,
            fontSize: 13,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.3,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '本周 ${plan.doneDays}/7 天练完',
          style: TextStyle(
            color: AppDesignTokens.textPrimary,
            fontSize: 22,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 14),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: AppDesignTokens.brandGreen,
            foregroundColor: AppDesignTokens.onAccent,
            minimumSize: const Size.fromHeight(50),
          ),
          onPressed: () => _openDay(context, today.index),
          child: Text(
            today.isDone ? '再练一次第${today.index + 1}天' : '继续第${today.index + 1}天',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
        ),
        const SizedBox(height: 18),
        for (final OralPlanDay day in plan.days)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Material(
              color: AppDesignTokens.appWhite,
              borderRadius: BorderRadius.circular(16),
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () => _openDay(context, day.index),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppDesignTokens.borderGray),
                  ),
                  child: Row(
                    children: <Widget>[
                      SizedBox(
                        width: 40,
                        child: Text(
                          '${day.doneSteps.length}/4',
                          style: TextStyle(
                            color: day.isDone
                                ? AppDesignTokens.brandGreenDark
                                : AppDesignTokens.textSecondary,
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              day.title,
                              style: TextStyle(
                                color: AppDesignTokens.textPrimary,
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              day.sentences
                                  .map((OralPlanSentence s) => s.zh)
                                  .join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: AppDesignTokens.textSecondary,
                                fontSize: 12.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      Icon(
                        day.isDone
                            ? Icons.check_circle_rounded
                            : Icons.chevron_right_rounded,
                        color: day.isDone
                            ? AppDesignTokens.brandGreen
                            : AppDesignTokens.textSecondary,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        const SizedBox(height: 10),
        TextButton(
          onPressed: () => ref.read(oralPlanProvider.notifier).clear(),
          child: Text(
            '换一份计划',
            style: TextStyle(color: AppDesignTokens.textSecondary),
          ),
        ),
      ],
    );
  }

  void _openDay(BuildContext context, int index) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => OralPlanDayScreen(dayIndex: index),
      ),
    );
  }
}