import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../shared/presentation/pad/app_design_tokens.dart';
import '../domain/exam_registry.dart';
import 'exam_profile_provider.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';

/// Goal picker: first-class category chips for every exam path.
class ExamSelectScreen extends ConsumerStatefulWidget {
  const ExamSelectScreen({
    super.key,
    this.initialTrack,
    this.initialFamilyId,
  });

  final ExamTrack? initialTrack;
  final String? initialFamilyId;

  @override
  ConsumerState<ExamSelectScreen> createState() => _ExamSelectScreenState();
}

class _ExamSelectScreenState extends ConsumerState<ExamSelectScreen> {
  late ExamSelectCategory _category = _resolveInitialCategory();
  late String? _familyId = widget.initialFamilyId;
  String? _ieltsBand;

  ExamSelectCategory _resolveInitialCategory() {
    final ExamFamily? family = examFamilyById(widget.initialFamilyId);
    if (family != null) return examSelectCategoryForFamily(family);
    final ExamTrack? track = widget.initialTrack;
    if (track == null) return ExamSelectCategory.primary;
    return switch (track) {
      ExamTrack.k12 => ExamSelectCategory.primary,
      ExamTrack.cambridge => ExamSelectCategory.cambridge,
      ExamTrack.cet => ExamSelectCategory.cet,
      ExamTrack.postgraduate => ExamSelectCategory.postgraduate,
      ExamTrack.ielts => ExamSelectCategory.ielts,
      ExamTrack.toefl => ExamSelectCategory.toefl,
      ExamTrack.us => ExamSelectCategory.us,
    };
  }

  void _onCategorySelected(ExamSelectCategory category) {
    setState(() {
      _category = category;
      _familyId = null;
      _ieltsBand = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final List<ExamFamily> families = examFamiliesForSelectCategory(_category);

    return Scaffold(
      backgroundColor: AppDesignTokens.softWhite,
      appBar: AppBar(
        leading: secondaryBackLeading(context),
        title: const Text('选择考试目标'),
        backgroundColor: AppDesignTokens.softWhite,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
      ),
      body: Column(
        children: <Widget>[
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              children: <Widget>[
                Text(
                  '考试类别',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: AppDesignTokens.textSecondary,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    for (final ExamSelectCategory category
                        in ExamSelectCategory.values)
                      ChoiceChip(
                        label: Text(category.label),
                        selected: _category == category,
                        selectedColor: AppDesignTokens.selectedSurface,
                        backgroundColor: AppDesignTokens.appWhite,
                        side: BorderSide(
                          color: _category == category
                              ? AppDesignTokens.brandGreen.withValues(
                                  alpha: 0.55,
                                )
                              : AppDesignTokens.borderGray,
                        ),
                        labelStyle: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: _category == category
                              ? AppDesignTokens.brandGreen
                              : AppDesignTokens.textPrimary,
                        ),
                        onSelected: (_) => _onCategorySelected(category),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  _category.subtitle,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppDesignTokens.textSecondary,
                  ),
                ),
                const SizedBox(height: 16),
                for (final ExamFamily f in families) ...<Widget>[
                  _FamilyRow(
                    title: f.label,
                    subtitle:
                        f.targetHint.isEmpty ? '按考纲练习' : f.targetHint,
                    selected: _familyId == f.id,
                    onTap: () => setState(() {
                      _familyId = f.id;
                      if (f.id != 'ielts_ac' && f.id != 'ielts_gt') {
                        _ieltsBand = null;
                      }
                    }),
                  ),
                  const SizedBox(height: 10),
                ],
                if (_familyId == 'ielts_ac' || _familyId == 'ielts_gt') ...<Widget>[
                  const SizedBox(height: 8),
                  Text(
                    '目标分数',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: AppDesignTokens.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: <Widget>[
                      for (final String band in kIeltsTargetBands)
                        ChoiceChip(
                          label: Text(band),
                          selected: _ieltsBand == band,
                          selectedColor: AppDesignTokens.selectedSurface,
                          backgroundColor: AppDesignTokens.appWhite,
                          side: BorderSide(
                            color: _ieltsBand == band
                                ? AppDesignTokens.brandGreen.withValues(
                                    alpha: 0.55,
                                  )
                                : AppDesignTokens.borderGray,
                          ),
                          labelStyle: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: _ieltsBand == band
                                ? AppDesignTokens.brandGreen
                                : AppDesignTokens.textPrimary,
                          ),
                          onSelected: (_) =>
                              setState(() => _ieltsBand = band),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Column(
                children: <Widget>[
                  SizedBox(
                    width: double.infinity,
                    height: 54,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: AppDesignTokens.brandGreen,
                        foregroundColor: AppDesignTokens.onAccent,
                        disabledBackgroundColor: AppDesignTokens.softGray,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      onPressed: _familyId == null
                          ? null
                          : () async {
                              await ref
                                  .read(examProfileProvider.notifier)
                                  .setFamily(
                                    _familyId!,
                                    targetScore: _ieltsBand,
                                  );
                              if (context.mounted) {
                                context.go('/exam');
                              }
                            },
                      child: const Text(
                        '保存目标',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                        ),
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () async {
                      await ref
                          .read(examProfileProvider.notifier)
                          .clearExamTarget();
                      if (context.mounted) {
                        context.go('/home');
                      }
                    },
                    child: Text(
                      '清除考试目标',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: AppDesignTokens.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FamilyRow extends StatelessWidget {
  const _FamilyRow({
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
                  ? AppDesignTokens.brandGreen.withValues(alpha: 0.55)
                  : AppDesignTokens.borderGray,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 16, 14, 16),
            child: Row(
              children: <Widget>[
                if (selected)
                  Container(
                    width: 4,
                    height: 40,
                    margin: const EdgeInsets.only(right: 12),
                    decoration: BoxDecoration(
                      color: AppDesignTokens.brandGreen,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  )
                else
                  const SizedBox(width: 16),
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
                      : Icons.circle_outlined,
                  color: selected
                      ? AppDesignTokens.brandGreen
                      : AppDesignTokens.borderGray,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
