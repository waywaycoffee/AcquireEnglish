import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../router/app_router.dart';
import '../../../digital_human/data/digital_human_catalog.dart';
import '../../../settings/presentation/settings_provider.dart';
import '../../../shared/presentation/pad/app_design_tokens.dart';
import '../../../words/domain/learner_level.dart';
import '../../../words/presentation/estimated_vocabulary_provider.dart';
import '../../../words/presentation/vocabulary_placement_provider.dart';
import 'level_vocab_book_modules.dart';

/// Home › 配置 — book covers + product cards + compact partner row.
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
    final DigitalHumanPersona selected =
        ref.watch(learningSettingsProvider).selectedDigitalHuman;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const LevelVocabBookModules(showStartButton: false),
        const SizedBox(height: 18),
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
        const SizedBox(height: 12),
        _ConfigProductCard(
          key: const Key('home-config-digital-human'),
          icon: Icons.smart_toy_outlined,
          title: '选定数字人',
          lines: <String>[
            '当前：${selected.displayName}',
            '点下方头像即可切换伙伴',
          ],
          cta: '去配置',
          accent: accent,
          ink: ink,
          muted: muted,
          surface: surface,
          border: border,
          onTap: () => _openFullPicker(context, ref),
        ),
        const SizedBox(height: 18),
        _CompactPartnerRow(
          onAdd: () => _openFullPicker(context, ref),
        ),
      ],
    );
  }
}

Future<void> _openFullPicker(BuildContext context, WidgetRef ref) async {
  final Color accent = AppDesignTokens.navAccent;
  final String selectedId = ref.read(learningSettingsProvider).digitalHumanId;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppDesignTokens.appWhite,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (BuildContext sheetContext) {
      return SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppDesignTokens.borderGray,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                '选择数字人形象',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                  color: AppDesignTokens.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '点头像即可切换学习伙伴',
                style: TextStyle(
                  fontSize: 13,
                  color: AppDesignTokens.textSecondary,
                ),
              ),
              const SizedBox(height: 16),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height * 0.45,
                ),
                child: GridView.builder(
                  shrinkWrap: true,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 4,
                    mainAxisSpacing: 14,
                    crossAxisSpacing: 12,
                    childAspectRatio: 0.78,
                  ),
                  itemCount: digitalHumanCatalog.length,
                  itemBuilder: (BuildContext context, int index) {
                    final DigitalHumanPersona persona =
                        digitalHumanCatalog[index];
                    final bool active = persona.id == selectedId;
                    return InkWell(
                      onTap: () {
                        ref
                            .read(learningSettingsProvider.notifier)
                            .setDigitalHumanId(persona.id);
                        Navigator.of(sheetContext).pop();
                      },
                      borderRadius: BorderRadius.circular(16),
                      child: Column(
                        children: <Widget>[
                          Expanded(
                            child: AspectRatio(
                              aspectRatio: 1,
                              child: Stack(
                                clipBehavior: Clip.none,
                                children: <Widget>[
                                  Container(
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: active
                                            ? accent
                                            : AppDesignTokens.borderGray,
                                        width: active ? 2.5 : 1,
                                      ),
                                    ),
                                    child: ClipOval(
                                      child: Image.asset(
                                        persona.assetPath,
                                        fit: BoxFit.cover,
                                        width: double.infinity,
                                        height: double.infinity,
                                      ),
                                    ),
                                  ),
                                  if (active)
                                    Positioned(
                                      right: 0,
                                      bottom: 0,
                                      child: Container(
                                        width: 18,
                                        height: 18,
                                        decoration: BoxDecoration(
                                          color: accent,
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: AppDesignTokens.appWhite,
                                            width: 1.5,
                                          ),
                                        ),
                                        child: const Icon(
                                          Icons.check_rounded,
                                          size: 12,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            persona.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: AppDesignTokens.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// Circular avatar strip — no tall cards / filter chips / CTA clutter.
class _CompactPartnerRow extends ConsumerWidget {
  const _CompactPartnerRow({required this.onAdd});

  final VoidCallback onAdd;

  static const double _size = 56;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String selectedId = ref.watch(
      learningSettingsProvider.select(
        (LearningSettingsState s) => s.digitalHumanId,
      ),
    );
    final Color accent = AppDesignTokens.navAccent;
    // Full finished catalog (not a 4-item preview). Scroll horizontally.
    final List<DigitalHumanPersona> shown =
        List<DigitalHumanPersona>.of(digitalHumanCatalog);

    return SizedBox(
      height: _size + 22,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: shown.length + 1,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (BuildContext context, int index) {
          if (index >= shown.length) {
            return _AddPartnerChip(size: _size, onTap: onAdd);
          }
          final DigitalHumanPersona persona = shown[index];
          final bool active = persona.id == selectedId;
          return _PartnerAvatarChip(
            persona: persona,
            selected: active,
            size: _size,
            accent: accent,
            onTap: () {
              ref
                  .read(learningSettingsProvider.notifier)
                  .setDigitalHumanId(persona.id);
            },
          );
        },
      ),
    );
  }
}

class _PartnerAvatarChip extends StatelessWidget {
  const _PartnerAvatarChip({
    required this.persona,
    required this.selected,
    required this.size,
    required this.accent,
    required this.onTap,
  });

  final DigitalHumanPersona persona;
  final bool selected;
  final double size;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      customBorder: const CircleBorder(),
      child: SizedBox(
        width: size,
        height: size + 18,
        child: Column(
          children: <Widget>[
            Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                Container(
                  width: size,
                  height: size,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: selected ? accent : AppDesignTokens.borderGray,
                      width: selected ? 2.5 : 1,
                    ),
                  ),
                  child: ClipOval(
                    child: Image.asset(
                      persona.assetPath,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => ColoredBox(
                        color: AppDesignTokens.navAccentSoft,
                        child: Icon(
                          Icons.person_rounded,
                          color: accent,
                        ),
                      ),
                    ),
                  ),
                ),
                if (selected)
                  Positioned(
                    right: -2,
                    bottom: -2,
                    child: Container(
                      width: 18,
                      height: 18,
                      decoration: BoxDecoration(
                        color: accent,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: AppDesignTokens.appWhite,
                          width: 1.5,
                        ),
                      ),
                      child: const Icon(
                        Icons.check_rounded,
                        size: 12,
                        color: Colors.white,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _AddPartnerChip extends StatelessWidget {
  const _AddPartnerChip({required this.size, required this.onTap});

  final double size;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Color accent = AppDesignTokens.navAccent;
    return InkWell(
      onTap: onTap,
      customBorder: const CircleBorder(),
      child: SizedBox(
        width: size + 8,
        child: Column(
          children: <Widget>[
            Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: accent, width: 1.5),
              ),
              child: Icon(Icons.add_rounded, color: accent, size: 26),
            ),
            const SizedBox(height: 4),
            Text(
              '添加伙伴',
              style: TextStyle(
                color: accent,
                fontSize: 10,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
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
