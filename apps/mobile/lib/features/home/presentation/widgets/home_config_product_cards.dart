import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../router/app_router.dart';
import '../../../phrases/presentation/chunk_studio.dart';
import '../../../shared/presentation/pad/app_design_tokens.dart';
import '../../../words/domain/learner_level.dart';
import '../../../words/presentation/estimated_vocabulary_provider.dart';
import '../../../words/presentation/vocabulary_placement_provider.dart';
import 'level_vocab_book_modules.dart';

/// Home › 配置 — book covers + product cards.
///
/// Book covers reuse the existing 精美书皮; no full-tab visual redesign until a
/// Pencil mock is confirmed (see design-image-confirm).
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
        const LevelVocabBookModules(showStartButton: false),
        const SizedBox(height: 18),
        _ConfigProductCard(
          key: const Key('home-chunk-studio'),
          icon: Icons.auto_stories_outlined,
          title: '语块情景课',
          lines: const <String>['跟老师听例句、练搭配', '用复习语块编故事'],
          cta: '去练习',
          accent: accent,
          ink: ink,
          muted: muted,
          surface: surface,
          border: border,
          onTap: () => openChunkStudio(context),
        ),
        const SizedBox(height: 12),
        _ConfigProductCard(
          key: const Key('home-config-wordbook'),
          icon: Icons.menu_book_rounded,
          title: '设置词书',
          lines: const <String>[
            '选择单词 / 短语 / 句型词书',
            '决定今日新学与复习范围',
          ],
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
          lines: const <String>[
            '考试 / 阶段目标',
            '用于辅导选材，不自动推定水平',
          ],
          cta: '去配置',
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
          icon: Icons.assignment_outlined,
          title: '水平测试',
          lines: <String>[
            hasPlacement ? '当前 $levelLabel' : '词汇量 · CEFR 估级',
            hasPlacement ? '可随时重新测试' : '测完后推荐与配额更准',
          ],
          cta: hasPlacement ? '去查看' : '去配置',
          accent: accent,
          ink: ink,
          muted: muted,
          surface: surface,
          border: border,
          onTap: () => context.push(
            hasPlacement
                ? SGRoute.growth.route
                : '${SGRoute.vocabularyPlacement.route}?firstOpen=1&mode=quick',
          ),
        ),
      ],
    );
  }
}

class _ConfigProductCard extends StatelessWidget {
  const _ConfigProductCard({
    required this.icon,
    required this.title,
    required this.lines,
    required this.cta,
    required this.accent,
    required this.ink,
    required this.muted,
    required this.surface,
    required this.border,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String title;
  final List<String> lines;
  final String cta;
  final Color accent;
  final Color ink;
  final Color muted;
  final Color surface;
  final Color border;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: surface,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: border),
          ),
          child: Row(
            children: <Widget>[
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.16),
                  shape: BoxShape.circle,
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
                    const SizedBox(height: 4),
                    for (final String line in lines)
                      Text(
                        line,
                        style: TextStyle(
                          color: muted,
                          fontSize: 12,
                          height: 1.35,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: accent,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      cta,
                      style: TextStyle(
                        color: AppDesignTokens.onAccent,
                        fontWeight: FontWeight.w800,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(width: 2),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 16,
                      color: AppDesignTokens.onAccent,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
