import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../navigation/presentation/navigation_destination.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';
import '../data/exam_error_book_store.dart';
import '../data/exam_progress_store.dart';
import '../domain/exam_profile.dart';
import '../domain/exam_registry.dart';
import '../domain/exam_weakness.dart';
import 'exam_profile_provider.dart';
import 'exam_planner_entry.dart';
import 'exam_weakness_provider.dart';

/// Dark-first exam home (v2): hero + one CTA + skill chips + calm today rows.
class ExamHomeScreen extends ConsumerWidget {
  const ExamHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ExamProfile profile = ref.watch(examProfileProvider);
    final ExamFamily? family = profile.family;
    final ExamWeaknessReport? weakness = ref.watch(examWeaknessProvider);
    final Map<String, int> progress = family == null
        ? const <String, int>{}
        : ref.watch(examProgressProvider).forFamily(family.id);
    final int errorCount = family == null
        ? 0
        : ref
              .watch(examErrorBookProvider)
              .where(
                (ExamErrorItem e) =>
                    e.familyId == family.id || e.familyId.isEmpty,
              )
              .length;
    final int practiced = progress['practiced'] ?? 0;
    final int correct = progress['correct'] ?? 0;
    final double accuracy = practiced <= 0 ? 0 : correct / practiced;
    final String countdown = _countdownLabel(profile.targetDateIso);

    return PadScaffold(
      currentDestination: AppNavDestination.exam,
      showContinueLearning: false,
      topBar: PadTopBar(
        title: '考试备考',
        description: family == null
            ? '先选目标，再进入今日备考'
            : '${family.label} · CEFR ${profile.resolvedCefr}'
                  '${countdown.isEmpty ? '' : ' · $countdown'}',
        leading: padSidebarRevealLeading(ref),
      ),
      body: family == null
          ? ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: <Widget>[
                Text(
                  'ACQUIRE · EXAM',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                    color: AppDesignTokens.primaryBlueDark,
                  ),
                ),
                const SizedBox(height: 12),
                _EmptyTargetBody(ref: ref),
              ],
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
              children: <Widget>[
                Text(
                  'ACQUIRE · EXAM',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                    color: AppDesignTokens.primaryBlueDark,
                  ),
                ),
                const SizedBox(height: 10),
                _HeroTargetCard(
                  family: family,
                  cefr: profile.resolvedCefr,
                  countdown: countdown,
                  accuracy: accuracy,
                  onChange: () => context.push('/exam/select'),
                ),
                const SizedBox(height: 12),
                if (const {
                  'ket',
                  'pet',
                  'fce',
                  'kaoyan',
                  'toefl',
                  'ielts_ac',
                  'ielts_gt',
                  'zhongkao',
                  'gaokao',
                }.contains(family.id)) ...[
                  ExamPlannerEntry(family),
                  const SizedBox(height: 12),
                ],
                SizedBox(
                  width: double.infinity,
                  height: 54,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppDesignTokens.brandGreen,
                      foregroundColor: AppDesignTokens.onAccent,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    onPressed: () => context.push(
                      _continueRoute(
                        errorCount: errorCount,
                        weakness: weakness,
                      ),
                    ),
                    child: const Text(
                      '继续今日备考  →',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 22),
                Text(
                  '专项练习',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                    color: AppDesignTokens.textPrimary,
                  ),
                ),
                const SizedBox(height: 10),
                _SkillChipStrip(),
                const SizedBox(height: 22),
                Text(
                  '今日任务',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                    color: AppDesignTokens.textPrimary,
                  ),
                ),
                const SizedBox(height: 10),
                _TodayTaskList(errorCount: errorCount, weakness: weakness),
                const SizedBox(height: 18),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: _SecondaryLink(
                        label: '错题本',
                        onTap: () => context.push('/exam/errorbook'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _SecondaryLink(
                        label: '学习报告',
                        onTap: () => context.push('/exam/report'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _SecondaryLink(
                        label: '教材',
                        onTap: () => context.push('/reading/textbooks'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
    );
  }
}

String _continueRoute({
  required int errorCount,
  required ExamWeaknessReport? weakness,
}) {
  if (errorCount > 0) return '/exam/errorbook';
  final ExamSkillWeakness? weak = weakness?.topWeak;
  if (weak != null && weak.weakScore >= 0.25) return weak.route;
  return '/exam/listening';
}

String _countdownLabel(String? iso) {
  if (iso == null || iso.trim().isEmpty) return '';
  final DateTime? day = DateTime.tryParse(iso.trim());
  if (day == null) return '';
  final DateTime today = DateTime.now();
  final DateTime a = DateTime(today.year, today.month, today.day);
  final DateTime b = DateTime(day.year, day.month, day.day);
  final int diff = b.difference(a).inDays;
  if (diff > 0) return '距考 $diff 天';
  if (diff == 0) return '今天考试';
  return '已过考 ${-diff} 天';
}

Decoration _examSurfaceCard() => BoxDecoration(
  color: AppDesignTokens.appWhite,
  borderRadius: BorderRadius.circular(18),
  border: Border.all(color: AppDesignTokens.borderGray),
);

class _EmptyTargetBody extends StatelessWidget {
  const _EmptyTargetBody({required this.ref});

  final WidgetRef ref;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          '考试备考',
          style: TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.w900,
            color: AppDesignTokens.textPrimary,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          '先选考试目标，再进入今日备考与专项练习。',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            height: 1.45,
            color: AppDesignTokens.textSecondary,
          ),
        ),
        const SizedBox(height: 22),
        _PickRow(
          title: '高考英语',
          subtitle: '估分 · 真题专项',
          selected: true,
          onTap: () =>
              ref.read(examProfileProvider.notifier).setFamily('gaokao'),
        ),
        const SizedBox(height: 10),
        _PickRow(
          title: '中考英语',
          subtitle: '地区卷 · 听读词语法',
          selected: false,
          onTap: () =>
              ref.read(examProfileProvider.notifier).setFamily('zhongkao'),
        ),
        const SizedBox(height: 10),
        _PickRow(
          title: '新概念英语',
          subtitle: '教材书架 · Book 1–4',
          selected: false,
          onTap: () =>
              context.push('/reading/textbooks?stage=curriculum&grade=nce'),
        ),
        const SizedBox(height: 20),
        SizedBox(
          width: double.infinity,
          height: 54,
          child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppDesignTokens.brandGreen,
              foregroundColor: AppDesignTokens.onAccent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            onPressed: () => context.push('/exam/select'),
            child: const Text(
              '打开完整选题',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
            ),
          ),
        ),
      ],
    );
  }
}

class _PickRow extends StatelessWidget {
  const _PickRow({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Ink(
          decoration: BoxDecoration(
            color: AppDesignTokens.appWhite,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected
                  ? AppDesignTokens.brandGreen
                  : AppDesignTokens.borderGray,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 14, 16),
            child: Row(
              children: <Widget>[
                if (selected)
                  Container(
                    width: 4,
                    height: 42,
                    margin: const EdgeInsets.only(right: 12),
                    decoration: BoxDecoration(
                      color: AppDesignTokens.brandGreen,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w900,
                          color: AppDesignTokens.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppDesignTokens.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  selected
                      ? Icons.check_circle_rounded
                      : Icons.chevron_right_rounded,
                  color: selected
                      ? AppDesignTokens.brandGreen
                      : AppDesignTokens.textSecondary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HeroTargetCard extends StatelessWidget {
  const _HeroTargetCard({
    required this.family,
    required this.cefr,
    required this.countdown,
    required this.accuracy,
    required this.onChange,
  });

  final ExamFamily family;
  final String cefr;
  final String countdown;
  final double accuracy;
  final VoidCallback onChange;

  @override
  Widget build(BuildContext context) {
    final int pct = (accuracy * 100).round();
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onChange,
        child: Ink(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: <Color>[
                AppDesignTokens.isDark
                    ? const Color(0xFF222836)
                    : const Color(0xFF1A2332),
                AppDesignTokens.appWhite,
              ],
            ),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: AppDesignTokens.borderGray),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 18, 20),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        family.label.contains('英语')
                            ? family.label
                            : '${family.label}英语',
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w900,
                          color: AppDesignTokens.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'CEFR $cefr',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: AppDesignTokens.textSecondary,
                        ),
                      ),
                      if (countdown.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 8),
                        Text.rich(
                          TextSpan(
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: AppDesignTokens.textSecondary,
                            ),
                            children: <InlineSpan>[
                              const TextSpan(text: '距考 '),
                              TextSpan(
                                text: countdown.replaceFirst('距考 ', ''),
                                style: TextStyle(
                                  color: AppDesignTokens.brandGreen,
                                  fontWeight: FontWeight.w900,
                                  fontSize: 18,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                SizedBox(
                  width: 72,
                  height: 72,
                  child: Stack(
                    alignment: Alignment.center,
                    children: <Widget>[
                      SizedBox(
                        width: 72,
                        height: 72,
                        child: CircularProgressIndicator(
                          value: accuracy.clamp(0.0, 1.0),
                          strokeWidth: 6,
                          backgroundColor: AppDesignTokens.softGray,
                          color: AppDesignTokens.brandGreen,
                        ),
                      ),
                      Text(
                        '$pct%',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                          color: AppDesignTokens.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SkillChipStrip extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    const List<({String label, String route})> chips =
        <({String label, String route})>[
          (label: '听力', route: '/exam/listening'),
          (label: '阅读', route: '/exam/reading'),
          (label: '完形', route: '/exam/cloze'),
          (label: '语法', route: '/exam/grammar'),
          (label: '写作', route: '/writing'),
          (label: '整卷', route: '/exam/mock'),
        ];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: <Widget>[
          for (int i = 0; i < chips.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(width: 8),
            _SkillChip(
              label: chips[i].label,
              onTap: () => context.push(chips[i].route),
            ),
          ],
        ],
      ),
    );
  }
}

class _SkillChip extends StatelessWidget {
  const _SkillChip({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
        child: Ink(
          decoration: BoxDecoration(
            color: AppDesignTokens.appWhite,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: AppDesignTokens.borderGray),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Text(
              label,
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 14,
                color: AppDesignTokens.textPrimary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TodayTaskList extends StatelessWidget {
  const _TodayTaskList({required this.errorCount, required this.weakness});

  final int errorCount;
  final ExamWeaknessReport? weakness;

  @override
  Widget build(BuildContext context) {
    final List<_TaskSpec> tasks = <_TaskSpec>[];
    if (errorCount > 0) {
      tasks.add(
        _TaskSpec(
          icon: Icons.replay_rounded,
          title: '错题复习 · $errorCount 条',
          route: '/exam/errorbook',
        ),
      );
    }
    final ExamSkillWeakness? weak = weakness?.topWeak;
    if (weak != null && weak.weakScore >= 0.25) {
      tasks.add(
        _TaskSpec(
          icon: Icons.gps_fixed_rounded,
          title: '薄弱突破 · ${weak.label}',
          route: weak.route,
        ),
      );
    }
    if (tasks.isEmpty) {
      tasks.add(
        _TaskSpec(
          icon: Icons.headphones_outlined,
          title: '听力热身 · 开始摸底',
          route: '/exam/listening',
        ),
      );
    }
    if (tasks.length == 1) {
      tasks.add(
        _TaskSpec(
          icon: Icons.menu_book_outlined,
          title: '阅读专项 · 继续练习',
          route: '/exam/reading',
        ),
      );
    }

    return Container(
      decoration: _examSurfaceCard(),
      child: Column(
        children: <Widget>[
          for (int i = 0; i < tasks.length; i++) ...<Widget>[
            if (i > 0) Divider(height: 1, color: AppDesignTokens.borderGray),
            _TaskRow(spec: tasks[i]),
          ],
        ],
      ),
    );
  }
}

class _TaskSpec {
  const _TaskSpec({
    required this.icon,
    required this.title,
    required this.route,
  });

  final IconData icon;
  final String title;
  final String route;
}

class _TaskRow extends StatelessWidget {
  const _TaskRow({required this.spec});

  final _TaskSpec spec;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => context.push(spec.route),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
          child: Row(
            children: <Widget>[
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: AppDesignTokens.selectedSurface,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  spec.icon,
                  size: 20,
                  color: AppDesignTokens.brandGreen,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  spec.title,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: AppDesignTokens.textPrimary,
                  ),
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: AppDesignTokens.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SecondaryLink extends StatelessWidget {
  const _SecondaryLink({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        foregroundColor: AppDesignTokens.textPrimary,
        side: BorderSide(color: AppDesignTokens.borderGray),
        padding: const EdgeInsets.symmetric(vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      child: Text(label, style: const TextStyle(fontWeight: FontWeight.w800)),
    );
  }
}
