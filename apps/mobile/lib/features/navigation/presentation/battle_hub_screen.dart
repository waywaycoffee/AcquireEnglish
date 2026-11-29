import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../community/presentation/study_desk_screen.dart';
import '../../community/presentation/study_pk_screen.dart';
import '../../community/presentation/study_play_screen.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';
import '../../word_guard/domain/word_guard_assets.dart';
import '../../word_guard/domain/word_guard_collectibles.dart';
import '../../word_guard/presentation/word_guard_bag_sheet.dart';
import '../../word_guard/presentation/word_guard_collectibles_provider.dart';
import '../../word_guard/presentation/word_guard_play_screen.dart';
import 'navigation_destination.dart';

/// Top-level 对战 hub — real destinations already exist under community;
/// this screen is the bottom-nav entry that wires them together.
class BattleHubScreen extends ConsumerWidget {
  const BattleHubScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final WordGuardCollectiblesState bag =
        ref.watch(wordGuardCollectiblesProvider);
    final WordGuardPetDef pet = petDef(bag.equippedPet);
    return PadScaffold(
      currentDestination: AppNavDestination.battle,
      showContinueLearning: false,
      topBar: const PadTopBar(
        title: 'Battle',
        description: 'Word Guard · desk PK · check-in',
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: <Widget>[
          Text(
            'Guard the forest, PK recent words, or find a desk partner.',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: AppDesignTokens.textSecondary,
            ),
          ),
          const SizedBox(height: 12),
          Material(
            color: AppDesignTokens.appWhite,
            borderRadius: BorderRadius.circular(18),
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: () => showWordGuardBagSheet(context),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                child: Row(
                  children: <Widget>[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.asset(
                        WordGuardAssets.petIcon(pet.id),
                        width: 48,
                        height: 48,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => Text(
                          pet.emoji,
                          style: const TextStyle(fontSize: 28),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '森林背包 · ${pet.name}出战\n'
                        '🍬${bag.candy}  ✨${bag.shards}  🛡${bag.itemCount(WordGuardItemId.shieldCharm)}'
                        ' · 复习答对可收集',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          height: 1.35,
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
          ),
          const SizedBox(height: 16),
          _BattleEntryCard(
            key: const Key('battle-hub-desk'),
            icon: Icons.groups_2_rounded,
            title: '寻找同桌',
            subtitle: '优先真人配对；无人可配时分配练习搭子。',
            onTap: () => Navigator.of(context).push<void>(
              MaterialPageRoute<void>(
                builder: (_) => const StudyDeskScreen(),
              ),
            ),
          ),
          const SizedBox(height: 12),
          _BattleEntryCard(
            key: const Key('battle-hub-pk'),
            icon: Icons.flash_on_rounded,
            title: '近期单词 PK',
            subtitle: '约定题库，限时作答，看谁记得更牢。',
            onTap: () => Navigator.of(context).push<void>(
              MaterialPageRoute<void>(
                builder: (_) => const StudyPkScreen(),
              ),
            ),
          ),
          const SizedBox(height: 12),
          _BattleEntryCard(
            key: const Key('battle-hub-play'),
            icon: Icons.emoji_events_outlined,
            title: '一起练 · 打卡与大比武',
            subtitle: '完成复习打卡，参与服务器大比武。',
            onTap: () => Navigator.of(context).push<void>(
              MaterialPageRoute<void>(
                builder: (_) => const StudyPlayScreen(),
              ),
            ),
          ),
          const SizedBox(height: 12),
          _BattleEntryCard(
            key: const Key('battle-hub-word-guard'),
            icon: Icons.park_rounded,
            title: '单词守卫森林',
            subtitle: '听音辨词守住屏障 · 答错进复习 · 约 5 分钟一局',
            accent: true,
            onTap: () => Navigator.of(context).push<void>(
              MaterialPageRoute<void>(
                builder: (_) => const WordGuardPlayScreen(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BattleEntryCard extends StatelessWidget {
  const _BattleEntryCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.accent = false,
    super.key,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final Color chipBg =
        accent ? AppDesignTokens.successSoft : AppDesignTokens.skyLight;
    final Color chipFg =
        accent ? AppDesignTokens.brandGreenDark : AppDesignTokens.primaryBlueDark;
    return Material(
      color: accent ? AppDesignTokens.selectedSurface : AppDesignTokens.appWhite,
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            border: accent
                ? Border.all(
                    color: AppDesignTokens.brandGreen.withValues(alpha: 0.45),
                  )
                : null,
          ),
          child: Row(
            children: <Widget>[
              DecoratedBox(
                decoration: BoxDecoration(
                  color: chipBg,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: SizedBox(
                  width: 48,
                  height: 48,
                  child: Icon(icon, color: chipFg),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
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
