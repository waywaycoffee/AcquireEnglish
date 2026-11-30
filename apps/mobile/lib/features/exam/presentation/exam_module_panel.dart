import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../sync/data/acquire_api_client.dart';
import '../data/exam_generated_bank.dart';
import '../domain/exam_profile.dart';
import 'exam_profile_provider.dart';

/// Skill hub v2: current paper focus + type rows + import/generate footer.
class ExamModulePanel extends ConsumerStatefulWidget {
  const ExamModulePanel({
    required this.skill,
    required this.title,
    required this.blurb,
    required this.practiceRoute,
    this.importRoute,
    this.importLabel = '导入习题',
    this.generateCount = 8,
    this.extraActions = const <Widget>[],
    this.embeddedInScroll = false,
    this.typeRows = const <ExamSkillTypeRow>[],
    super.key,
  });

  /// grammar | cloze | reading | listening | writing | vocab | mock
  final String skill;
  final String title;
  final String blurb;
  final String practiceRoute;
  final String? importRoute;
  final String importLabel;
  final int generateCount;
  final List<Widget> extraActions;

  /// When true, use Column (parent owns scrolling).
  final bool embeddedInScroll;

  /// Optional drill-down rows under 题型.
  final List<ExamSkillTypeRow> typeRows;

  @override
  ConsumerState<ExamModulePanel> createState() => _ExamModulePanelState();
}

class ExamSkillTypeRow {
  const ExamSkillTypeRow({
    required this.label,
    required this.route,
    this.accuracyLabel,
  });

  final String label;
  final String route;
  final String? accuracyLabel;
}

class _ExamModulePanelState extends ConsumerState<ExamModulePanel> {
  bool _generating = false;

  Future<void> _generate() async {
    if (_generating) return;
    final ExamProfile profile = ref.read(examProfileProvider);
    final String? familyId = profile.familyId;
    if (familyId == null || familyId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先选择考试目标')),
      );
      return;
    }
    setState(() => _generating = true);
    try {
      final List<Map<String, dynamic>> items =
          await ref.read(acquireApiClientProvider).generateExamItems(
                familyId: familyId,
                skill: widget.skill == 'mock' ? 'mock' : widget.skill,
                count: widget.generateCount,
                gradeHint: profile.family?.label ?? '',
                cefr: profile.resolvedCefr,
              );
      if (!mounted) return;
      if (items.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('生成失败，请稍后重试')),
        );
        return;
      }
      final String bankSkill =
          widget.skill == 'mock' ? 'vocab' : widget.skill;
      final int added = await ref.read(examGeneratedBankProvider).append(
            familyId: familyId,
            skill: bankSkill,
            items: items,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已生成并入库 $added 组，可直接练习')),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('评测服务暂未开通，请稍后重试')),
      );
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  List<ExamSkillTypeRow> get _defaultTypes {
    if (widget.typeRows.isNotEmpty) return widget.typeRows;
    return switch (widget.skill) {
      'listening' => <ExamSkillTypeRow>[
          ExamSkillTypeRow(
            label: '短对话',
            route: widget.practiceRoute,
            accuracyLabel: '准确率 —',
          ),
          ExamSkillTypeRow(
            label: '长对话',
            route: widget.practiceRoute,
            accuracyLabel: '准确率 —',
          ),
          ExamSkillTypeRow(
            label: '独白',
            route: widget.practiceRoute,
            accuracyLabel: '准确率 —',
          ),
        ],
      'reading' => <ExamSkillTypeRow>[
          ExamSkillTypeRow(
            label: '细节理解',
            route: widget.practiceRoute,
          ),
          ExamSkillTypeRow(
            label: '主旨大意',
            route: widget.practiceRoute,
          ),
          ExamSkillTypeRow(
            label: '推理判断',
            route: widget.practiceRoute,
          ),
        ],
      'cloze' => <ExamSkillTypeRow>[
          ExamSkillTypeRow(label: '词义辨析', route: widget.practiceRoute),
          ExamSkillTypeRow(label: '逻辑衔接', route: widget.practiceRoute),
        ],
      'grammar' => <ExamSkillTypeRow>[
          ExamSkillTypeRow(label: '时态语态', route: widget.practiceRoute),
          ExamSkillTypeRow(label: '从句', route: widget.practiceRoute),
          ExamSkillTypeRow(label: '非谓语', route: widget.practiceRoute),
        ],
      _ => const <ExamSkillTypeRow>[],
    };
  }

  @override
  Widget build(BuildContext context) {
    final ExamProfile profile = ref.watch(examProfileProvider);
    final String? familyId = profile.familyId;
    final int bankCount = familyId == null
        ? 0
        : ref
            .watch(examGeneratedBankProvider)
            .itemsFor(
              familyId: familyId,
              skill: widget.skill == 'mock' ? 'vocab' : widget.skill,
            )
            .length;
    final List<ExamSkillTypeRow> types = _defaultTypes;
    final int done = bankCount.clamp(0, 20);
    final int total = bankCount > 0 ? (bankCount < 20 ? 20 : bankCount) : 20;

    final List<Widget> children = <Widget>[
      Text(
        widget.title,
        style: TextStyle(
          fontSize: 24,
          fontWeight: FontWeight.w900,
          color: AppDesignTokens.textPrimary,
        ),
      ),
      if (profile.family != null) ...<Widget>[
        const SizedBox(height: 4),
        Text(
          profile.family!.label,
          style: TextStyle(
            fontWeight: FontWeight.w700,
            color: AppDesignTokens.textSecondary,
          ),
        ),
      ],
      const SizedBox(height: 16),
      Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
        decoration: BoxDecoration(
          color: AppDesignTokens.appWhite,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppDesignTokens.borderGray),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(
                  Icons.insights_rounded,
                  size: 18,
                  color: AppDesignTokens.brandGreen,
                ),
                const SizedBox(width: 6),
                Text(
                  '当前试卷',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: AppDesignTokens.brandGreen,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              bankCount > 0
                  ? '${widget.title.replaceAll('模块', '')}练习 · 本地 $bankCount 组'
                  : '${widget.title.replaceAll('模块', '')}摸底 · 第 1 套',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w900,
                color: AppDesignTokens.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              widget.blurb,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                height: 1.35,
                fontWeight: FontWeight.w600,
                color: AppDesignTokens.textSecondary,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: <Widget>[
                Text(
                  '进度',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppDesignTokens.textSecondary,
                  ),
                ),
                const Spacer(),
                Text(
                  bankCount > 0 ? '$done / $total' : '0 / 20',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: AppDesignTokens.brandGreen,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: bankCount <= 0 ? 0 : (done / total).clamp(0.0, 1.0),
                minHeight: 8,
                backgroundColor: AppDesignTokens.softGray,
                color: AppDesignTokens.brandGreen,
              ),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton.icon(
                onPressed: () => context.push(widget.practiceRoute),
                style: FilledButton.styleFrom(
                  backgroundColor: AppDesignTokens.brandGreen,
                  foregroundColor: AppDesignTokens.onAccent,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                icon: const Icon(Icons.play_arrow_rounded),
                label: const Text(
                  '开始练习',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ],
        ),
      ),
      if (types.isNotEmpty) ...<Widget>[
        const SizedBox(height: 20),
        Text(
          '题型',
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w900,
            color: AppDesignTokens.textPrimary,
          ),
        ),
        const SizedBox(height: 10),
        for (final ExamSkillTypeRow row in types) ...<Widget>[
          _TypeRow(row: row),
          const SizedBox(height: 8),
        ],
      ],
      ...widget.extraActions,
      const SizedBox(height: 18),
      Row(
        children: <Widget>[
          if (widget.importRoute != null)
            Expanded(
              child: TextButton.icon(
                onPressed: () => context.push(widget.importRoute!),
                icon: Icon(
                  Icons.download_outlined,
                  color: AppDesignTokens.brandGreen,
                ),
                label: Text(
                  widget.importLabel.contains('导入')
                      ? '导入真题'
                      : widget.importLabel,
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: AppDesignTokens.textPrimary,
                  ),
                ),
              ),
            ),
          Expanded(
            child: TextButton.icon(
              onPressed: _generating ? null : () => unawaited(_generate()),
              icon: _generating
                  ? SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppDesignTokens.brandGreen,
                      ),
                    )
                  : Icon(
                      Icons.auto_awesome_rounded,
                      color: AppDesignTokens.brandGreen,
                    ),
              label: Text(
                _generating ? '生成中…' : 'AI 生成',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: AppDesignTokens.textPrimary,
                ),
              ),
            ),
          ),
        ],
      ),
    ];

    if (widget.embeddedInScroll) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: children,
    );
  }
}

class _TypeRow extends StatelessWidget {
  const _TypeRow({required this.row});

  final ExamSkillTypeRow row;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => context.push(row.route),
        child: Ink(
          decoration: BoxDecoration(
            color: AppDesignTokens.appWhite,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppDesignTokens.borderGray),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    row.label,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                      color: AppDesignTokens.textPrimary,
                    ),
                  ),
                ),
                if (row.accuracyLabel != null)
                  Text(
                    row.accuracyLabel!,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppDesignTokens.textSecondary,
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
      ),
    );
  }
}
