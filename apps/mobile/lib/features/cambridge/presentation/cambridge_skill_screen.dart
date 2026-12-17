import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../exam/presentation/exam_profile_provider.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';
import '../domain/cambridge_catalog.dart';
import 'cambridge_widgets.dart';

class CambridgeSkillScreen extends ConsumerWidget {
  const CambridgeSkillScreen({
    required this.levelId,
    required this.skillId,
    super.key,
  });

  final String levelId;
  final String skillId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final CambridgeLevel? level = cambridgeLevelById(levelId);
    final CambridgeSkill? skill = cambridgeSkillById(skillId);
    if (level == null || skill == null) {
      return Scaffold(
        backgroundColor: AppDesignTokens.softWhite,
        appBar: AppBar(
          leading: secondaryBackLeading(context),
          title: const Text('剑桥英语'),
        ),
        body: const Center(child: Text('没有这一项')),
      );
    }
    final List<CambridgePart> parts = cambridgePartsForSkill(level, skill.id);
    final List<CambridgePack> packs = cambridgePacksForSkill(level, skill.id);
    final List<CambridgePractice> tasks = switch (skill.id) {
      CambridgeSkillId.writing => level.writingTasks,
      CambridgeSkillId.speaking => level.speakingTasks,
      _ => const <CambridgePractice>[],
    };
    return Scaffold(
      backgroundColor: AppDesignTokens.softWhite,
      appBar: AppBar(
        leading: secondaryBackLeading(context),
        title: Text('${level.code} · ${skill.title}'),
        backgroundColor: AppDesignTokens.softWhite,
        foregroundColor: AppDesignTokens.textPrimary,
        elevation: 0,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: <Widget>[
          Text(
            skill.subtitle,
            style: TextStyle(
              color: AppDesignTokens.textSecondary,
              fontSize: 13,
              height: 1.4,
            ),
          ),
          if (skill.id == CambridgeSkillId.vocab) ...<Widget>[
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppDesignTokens.navAccent,
                  foregroundColor: AppDesignTokens.onAccent,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: () => context.push(cambridgeVocabCatalogRoute()),
                child: const Text(
                  '打开剑桥词书',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ],
          if (skill.id == CambridgeSkillId.listening) ...<Widget>[
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppDesignTokens.navAccent,
                  foregroundColor: AppDesignTokens.onAccent,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: () async {
                  await ref
                      .read(examProfileProvider.notifier)
                      .setFamily(level.familyId);
                  if (context.mounted) context.push('/exam/listening');
                },
                child: const Text(
                  '去做听力练习',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ],
          if (skill.id == CambridgeSkillId.speaking) ...<Widget>[
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppDesignTokens.navAccent,
                  foregroundColor: AppDesignTokens.onAccent,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: () => context.go('/oral'),
                child: const Text(
                  '打开口语陪练',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ],
          if (tasks.isNotEmpty) ...<Widget>[
            const SizedBox(height: 20),
            CambridgeSectionTitle(
              skill.id == CambridgeSkillId.writing ? '现在就写' : '开口练',
            ),
            const SizedBox(height: 10),
            for (final CambridgePractice task in tasks) ...<Widget>[
              CambridgeSurface(
                onTap: task.editorPrompt.isEmpty
                    ? null
                    : () => context.push(cambridgeWritingRoute(task)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      task.title,
                      style: TextStyle(
                        color: AppDesignTokens.textPrimary,
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      task.brief,
                      style: TextStyle(
                        color: AppDesignTokens.textSecondary,
                        fontSize: 13,
                        height: 1.4,
                      ),
                    ),
                    if (task.editorPrompt.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 8),
                      Text(
                        task.targetWords > 0
                            ? '去写作 · 约 ${task.targetWords} 词'
                            : '去写作',
                        style: TextStyle(
                          color: AppDesignTokens.navAccent,
                          fontWeight: FontWeight.w800,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ],
          ],
          if (parts.isNotEmpty) ...<Widget>[
            const SizedBox(height: 12),
            const CambridgeSectionTitle('考试里这一项怎么考'),
            const SizedBox(height: 10),
            for (final CambridgePart part in parts) ...<Widget>[
              CambridgeSurface(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      part.title,
                      style: TextStyle(
                        color: AppDesignTokens.textPrimary,
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      part.questions > 0
                          ? '${part.detail}（${part.questions} 题）'
                          : part.detail,
                      style: TextStyle(
                        color: AppDesignTokens.textSecondary,
                        fontSize: 13,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ],
          ],
          if (packs.isNotEmpty) ...<Widget>[
            const SizedBox(height: 12),
            const CambridgeSectionTitle('资料'),
            const SizedBox(height: 10),
            for (final CambridgePack pack in packs) ...<Widget>[
              CambridgeSurface(
                onTap: pack.ready
                    ? () => context.push(cambridgeVocabCatalogRoute())
                    : null,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            pack.title,
                            style: TextStyle(
                              color: AppDesignTokens.textPrimary,
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            pack.detail,
                            style: TextStyle(
                              color: AppDesignTokens.textSecondary,
                              fontSize: 12,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    CambridgeStatusChip(ready: pack.ready),
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ],
          ],
        ],
      ),
    );
  }
}
