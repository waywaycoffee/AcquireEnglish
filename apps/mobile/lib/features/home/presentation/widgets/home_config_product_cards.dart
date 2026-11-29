import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../router/app_router.dart';
import '../../../digital_human/presentation/digital_human_picker.dart';
import '../../../shared/presentation/pad/app_design_tokens.dart';
import '../../../words/domain/learner_level.dart';
import '../../../words/presentation/estimated_vocabulary_provider.dart';
import '../../../words/presentation/vocabulary_placement_provider.dart';

/// Home › 配置 product cards (Pencil confirm-home-settings).
class HomeConfigProductCards extends ConsumerWidget {
  const HomeConfigProductCards({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Color accent = AppDesignTokens.navAccent;
    final Color ink = AppDesignTokens.textPrimary;
    final Color muted = AppDesignTokens.textSecondary;
    final Color surface = AppDesignTokens.appWhite;
    final Color border = AppDesignTokens.borderGray;

    final PlacementRow placement = ref.watch(vocabularyPlacementProvider);
    final bool hasPlacement = hasCompletedVocabularyPlacement(placement);
    final int? vocabulary = ref.watch(estimatedVocabularyProvider);
    final String cefr = cefrForVocabEstimate(vocabulary);
    final String levelLabel = hasPlacement
        ? (vocabulary != null ? '$cefr · 约 $vocabulary 词' : cefr)
        : '尚未测试';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _ConfigProductCard(
          key: const Key('home-config-wordbook'),
          icon: Icons.menu_book_rounded,
          title: '设置词书',
          subtitle: '单词 / 短语 / 句型词书',
          cta: '去配置',
          accent: accent,
          ink: ink,
          muted: muted,
          surface: surface,
          border: border,
          onTap: () => context.push('/words/syllabus'),
        ),
        const SizedBox(height: 12),
        _ConfigProductCard(
          key: const Key('home-learning-goal'),
          icon: Icons.flag_rounded,
          title: '学习目标',
          subtitle: '考试 / 阶段目标 · 用于选材难度',
          cta: '去设置',
          accent: accent,
          ink: ink,
          muted: muted,
          surface: surface,
          border: border,
          onTap: () => context.push('/learning-goal'),
        ),
        const SizedBox(height: 12),
        _ConfigProductCard(
          key: const Key('home-vocabulary-estimate'),
          icon: Icons.insights_rounded,
          title: '水平测试',
          subtitle: hasPlacement
              ? '当前 $levelLabel'
              : 'Vocabulary · CEFR 估级',
          cta: hasPlacement ? '查看' : '去测试',
          accent: accent,
          ink: ink,
          muted: muted,
          surface: surface,
          border: border,
          onTap: () => context.push(
            hasPlacement
                ? SGRoute.growth.route
                : '${SGRoute.vocabularyPlacement.route}?firstOpen=1',
          ),
          trailingExtra: hasPlacement
              ? TextButton(
                  key: const Key('home-vocabulary-retest'),
                  onPressed: () => context.push(
                    '${SGRoute.vocabularyPlacement.route}?retest=1',
                  ),
                  child: Text(
                    '重新测试',
                    style: TextStyle(
                      color: accent,
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                    ),
                  ),
                )
              : null,
        ),
        const SizedBox(height: 12),
        _ConfigProductCard(
          key: const Key('home-config-digital-human'),
          icon: Icons.face_retouching_natural_rounded,
          title: '选定数字人',
          subtitle: '学习伙伴形象与音色',
          cta: '管理',
          accent: accent,
          ink: ink,
          muted: muted,
          surface: surface,
          border: border,
          onTap: () {
            // Selection UI is the 当前伙伴 row below this card.
          },
        ),
        const SizedBox(height: 20),
        Text(
          '当前伙伴',
          style: TextStyle(
            color: ink,
            fontWeight: FontWeight.w800,
            fontSize: 15,
          ),
        ),
        const SizedBox(height: 10),
        const DigitalHumanPicker(),
      ],
    );
  }
}

class _ConfigProductCard extends StatelessWidget {
  const _ConfigProductCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.cta,
    required this.accent,
    required this.ink,
    required this.muted,
    required this.surface,
    required this.border,
    required this.onTap,
    this.trailingExtra,
    super.key,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String cta;
  final Color accent;
  final Color ink;
  final Color muted;
  final Color surface;
  final Color border;
  final VoidCallback onTap;
  final Widget? trailingExtra;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: border),
          ),
          child: Row(
            children: <Widget>[
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppDesignTokens.navAccentSoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: accent, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      style: TextStyle(
                        color: ink,
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: muted,
                        fontSize: 12,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              if (trailingExtra != null) trailingExtra!,
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  color: accent,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '$cta ›',
                  style: TextStyle(
                    color: AppDesignTokens.onAccent,
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
