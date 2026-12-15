import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../shared/presentation/pad/app_design_tokens.dart';
import '../data/exam_error_book_store.dart';
import '../data/exam_progress_store.dart';
import '../domain/exam_profile.dart';
import '../domain/exam_weakness.dart';
import 'exam_profile_provider.dart';
import 'exam_weakness_provider.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';

/// Learning report v2: ring score + weakness bars + two CTAs.
class ExamReportScreen extends ConsumerWidget {
  const ExamReportScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ExamProfile profile = ref.watch(examProfileProvider);
    final String familyId = profile.familyId ?? '';
    final Map<String, int> progress =
        ref.watch(examProgressProvider).forFamily(familyId);
    final ExamWeaknessReport? weakness = ref.watch(examWeaknessProvider);
    final List<ExamErrorItem> errors =
        ref.read(examErrorBookProvider.notifier).forFamily(familyId);

    final int practiced = progress['practiced'] ?? 0;
    final int correct = progress['correct'] ?? 0;
    final double accuracy = practiced <= 0 ? 0 : correct / practiced;
    final int pct = (accuracy * 100).round();
    final ExamSkillWeakness? topWeak = weakness?.topWeak;
    final List<ExamSkillWeakness> actionable =
        weakness?.actionable.take(4).toList(growable: false) ??
            const <ExamSkillWeakness>[];

    return Scaffold(
      backgroundColor: AppDesignTokens.softWhite,
      appBar: AppBar(
        leading: secondaryBackLeading(context),
        title: const Text('学习报告'),
        backgroundColor: AppDesignTokens.softWhite,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: <Widget>[
          const SizedBox(height: 12),
          Center(
            child: SizedBox(
              width: 148,
              height: 148,
              child: Stack(
                alignment: Alignment.center,
                children: <Widget>[
                  SizedBox(
                    width: 148,
                    height: 148,
                    child: CircularProgressIndicator(
                      value: accuracy.clamp(0.0, 1.0),
                      strokeWidth: 10,
                      backgroundColor: AppDesignTokens.softGray,
                      color: AppDesignTokens.brandGreen,
                    ),
                  ),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        '$pct',
                        style: TextStyle(
                          fontSize: 42,
                          fontWeight: FontWeight.w900,
                          height: 1,
                          color: AppDesignTokens.brandGreen,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '近况正确率',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppDesignTokens.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            '练习 $practiced · 错题 ${errors.length}',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: AppDesignTokens.textSecondary,
            ),
          ),
          const SizedBox(height: 28),
          Text(
            '薄弱知识点',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w900,
              color: AppDesignTokens.textPrimary,
            ),
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            decoration: BoxDecoration(
              color: AppDesignTokens.appWhite,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppDesignTokens.borderGray),
            ),
            child: actionable.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Text(
                      '暂无明显薄弱项。完成专项或客观卷后会出现诊断。',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        height: 1.4,
                        color: AppDesignTokens.textSecondary,
                      ),
                    ),
                  )
                : Column(
                    children: <Widget>[
                      for (int i = 0; i < actionable.length; i++) ...<Widget>[
                        if (i > 0)
                          Divider(
                            height: 1,
                            color: AppDesignTokens.borderGray,
                          ),
                        InkWell(
                          onTap: () => context.push(actionable[i].route),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            child: Row(
                              children: <Widget>[
                                SizedBox(
                                  width: 44,
                                  child: Text(
                                    actionable[i].label,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      color: AppDesignTokens.textPrimary,
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(6),
                                    child: LinearProgressIndicator(
                                      value: (1 - actionable[i].weakScore)
                                          .clamp(0.05, 1.0),
                                      minHeight: 8,
                                      backgroundColor: AppDesignTokens.softGray,
                                      color: AppDesignTokens.brandGreen,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  '${((1 - actionable[i].weakScore) * 100).round()}%',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    color: AppDesignTokens.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
          ),
          const SizedBox(height: 24),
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
              onPressed: () {
                if (topWeak != null && topWeak.weakScore >= 0.25) {
                  context.push(topWeak.route);
                } else {
                  context.push('/exam/practice');
                }
              },
              child: Text(
                topWeak != null && topWeak.weakScore >= 0.25
                    ? '突破${topWeak.label}'
                    : '去做专项训练',
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            height: 54,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: AppDesignTokens.brandGreen,
                side: BorderSide(color: AppDesignTokens.brandGreen),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              onPressed: () => context.push('/exam/errorbook'),
              child: const Text(
                '打开错题本',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
