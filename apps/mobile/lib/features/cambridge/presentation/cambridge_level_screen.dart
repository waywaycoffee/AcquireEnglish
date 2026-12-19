import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../exam/presentation/exam_profile_provider.dart';
import '../../sync/data/acquire_api_client.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';
import '../domain/cambridge_catalog.dart';
import 'cambridge_papers_screen.dart';
import 'cambridge_training.dart';
import 'cambridge_widgets.dart';
import 'cambridge_words_screen.dart';

class CambridgeLevelScreen extends ConsumerWidget {
  const CambridgeLevelScreen({required this.levelId, super.key});

  final String levelId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final CambridgeLevel? level = cambridgeLevelById(levelId);
    if (level == null) {
      return Scaffold(
        backgroundColor: AppDesignTokens.softWhite,
        appBar: AppBar(
          leading: secondaryBackLeading(context),
          title: const Text('剑桥英语'),
        ),
        body: const Center(child: Text('没有这一级')),
      );
    }
    final bool isTarget =
        ref.watch(examProfileProvider).familyId == level.familyId;
    return Scaffold(
      backgroundColor: AppDesignTokens.softWhite,
      appBar: AppBar(
        leading: secondaryBackLeading(context),
        title: Text('${level.code} · ${level.examName}'),
        backgroundColor: AppDesignTokens.softWhite,
        foregroundColor: AppDesignTokens.textPrimary,
        elevation: 0,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: <Widget>[
          Text(
            level.blurb,
            style: TextStyle(
              color: AppDesignTokens.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w700,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '${level.cefr} · ${level.durationLabel} · '
            '${level.wordTargetLabel}',
            style: TextStyle(
              color: AppDesignTokens.textSecondary,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 14),
          CambridgePlannerEntry(level: level),
          CambridgeReadingEntry(level: level),
          const SizedBox(height: 12),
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
              onPressed: isTarget
                  ? () => context.go('/exam')
                  : () async {
                      await ref
                          .read(examProfileProvider.notifier)
                          .setFamily(level.familyId);
                      if (context.mounted) context.go('/exam');
                    },
              child: Text(
                isTarget ? '已是备考目标，去测验' : '设为备考目标，去测验',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ),
          const SizedBox(height: 14),
          FilledButton.tonalIcon(
            icon: const Icon(Icons.assignment_outlined),
            label: const Text('备考中心 · 题型课、套卷与报告'),
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute(builder: (_) => CambridgePapersScreen(level)),
            ),
          ),
          const SizedBox(height: 14),
          CambridgeSurface(
            onTap: () {
              final base = ref
                  .read(acquireApiClientProvider)
                  .absoluteReadingMediaUrl(
                    '/api/content/media/oss/exam/cambridge/v1',
                  );
              Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) =>
                      CambridgeWordsScreen(level: level.id.name, base: base),
                ),
              );
            },
            child: const Row(
              children: [
                Icon(Icons.style_outlined),
                SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '每日词卡与拼写',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      Text('分级词包 · 先复习错词，再学新词'),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right),
              ],
            ),
          ),
          const SizedBox(height: 18),
          const CambridgeSectionTitle('六个专项'),
          const SizedBox(height: 10),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 1.7,
            children: <Widget>[
              for (final CambridgeSkill skill in kCambridgeSkills)
                CambridgeSurface(
                  onTap: () =>
                      context.push(cambridgeSkillRoute(level.id, skill.id)),
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        skill.title,
                        style: TextStyle(
                          color: AppDesignTokens.textPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        skill.subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppDesignTokens.textSecondary,
                          fontSize: 12,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 22),
          CambridgeTraining(level, key: ValueKey(level.id)),
          const SizedBox(height: 22),
          const CambridgeSectionTitle('卷面'),
          const SizedBox(height: 10),
          for (final CambridgePaper paper in level.papers) ...<Widget>[
            CambridgeSurface(
              onTap: () => context.push(
                cambridgeSkillRoute(level.id, CambridgeSkillId.papers),
              ),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          paper.title,
                          style: TextStyle(
                            color: AppDesignTokens.textPrimary,
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          paper.metaLabel,
                          style: TextStyle(
                            color: AppDesignTokens.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    '${paper.parts.length} 部分',
                    style: TextStyle(
                      color: AppDesignTokens.navAccent,
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
          ],
        ],
      ),
    );
  }
}
