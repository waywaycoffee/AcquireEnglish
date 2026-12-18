import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../cambridge/domain/cambridge_catalog.dart';
import '../../cambridge/presentation/cambridge_papers_screen.dart';
import '../../daily_path/domain/guided_plan.dart';
import '../../daily_path/presentation/guided_study_screen.dart';
import '../../daily_path/presentation/study_planner_entry.dart';
import '../data/exam_progress_store.dart';
import '../domain/exam_profile.dart';
import '../domain/exam_registry.dart';
import '../domain/exam_weakness.dart';
import 'exam_profile_provider.dart';
import 'exam_weakness_provider.dart';

class ExamPlannerEntry extends ConsumerWidget {
  const ExamPlannerEntry(this.family, {super.key});
  final ExamFamily family;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String id = family.id;
    final CambridgeLevel? level = cambridgeLevelById(id);
    if (level != null) return CambridgePlannerEntry(level: level);
    final ExamProfile profile = ref.watch(examProfileProvider);
    final ExamSkillWeakness? weak = ref
        .watch(examWeaknessProvider)
        ?.actionable
        .firstOrNull;
    final List<String> skills = switch (id) {
      'kaoyan' => const <String>['reading', 'cloze', 'grammar'],
      'toefl' ||
      'ielts_ac' ||
      'ielts_gt' => const <String>['reading', 'listening'],
      _ => const <String>['reading', 'grammar', 'listening', 'cloze'],
    };
    StudyUnit exercise(String skill) {
      final String tip = switch (skill) {
        'reading' => switch (id) {
          'kaoyan' => '先找段落转折和作者判断，排除把论据当结论的选项。',
          'ielts_ac' => '先看段落主题，再用同义替换定位论据。核对作者观点与事实。',
          'ielts_gt' => '读通知和说明时先圈出适用人群、日期和例外条件。',
          'toefl' => '区分讲解中的主要观点和支撑例子，给每段写一句摘要。',
          _ => '先圈出题干的时间和人物，再回到文章找证据。',
        },
        'listening' => '先看问题，记录关键信息，特别留意转折后的最终决定。',
        'grammar' => '找出句子主干，再检查时态、主谓一致和从句连接词。',
        'cloze' => '先通读理清段落关系，最后检查固定搭配。',
        _ => '先独立回忆词义，再核对语境和常见搭配。',
      };
      return StudyUnit(
        skill,
        skill,
        '${family.label} · ${examSkillLabel(skill)}',
        tip,
        (BuildContext ctx, _) async {
          final ProviderContainer container = ProviderScope.containerOf(
            ctx,
            listen: false,
          );
          if (container.read(examProfileProvider).familyId != id) return null;
          Map<String, int> stats() =>
              container.read(examProgressProvider).forFamily(id);
          final Map<String, int> before = stats();
          await ctx.push<void>('/exam/session?skill=$skill');
          if (!ctx.mounted) return null;
          final Map<String, int> after = stats();
          final int tried =
              (after['practiced'] ?? 0) - (before['practiced'] ?? 0);
          final int right = (after['correct'] ?? 0) - (before['correct'] ?? 0);
          if (tried <= 0 || right < 0 || right > tried) return null;
          return PartScore(right, tried, tried);
        },
      );
    }

    return StudyPlannerEntry(
      track: id,
      label: family.label,
      goal: profile.targetScore,
      date: profile.targetDateIso,
      goals: const <String>['打好基础', '专项突破', '考前冲刺'],
      menu: (_) async => StudyMenu(
        skills.map(exercise).toList(),
        exercise('vocab'),
        initialWeak: skills.contains(weak?.skill) ? weak?.skill : null,
        note: '使用现有专项题库。完成一组后返回这里更新进度，练习正确率不代表考试分数。',
      ),
    );
  }
}
