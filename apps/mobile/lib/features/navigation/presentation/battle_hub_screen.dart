import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../community/presentation/study_desk_screen.dart';
import '../../community/presentation/study_pk_screen.dart';
import '../../community/presentation/study_play_screen.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';
import '../../word_guard/domain/word_guard_assets.dart';
import '../../word_guard/presentation/forest_guard_web_screen.dart';
import 'navigation_destination.dart';

/// 游戏频道：默认进入「森林守卫」（弹珠 + 塔防 + 养成）。
/// 车道小游戏在今日学习 / 复习结束后弹出，不放在这里。
class BattleHubScreen extends ConsumerWidget {
  const BattleHubScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return PadScaffold(
      currentDestination: AppNavDestination.battle,
      showContinueLearning: false,
      topBar: const PadTopBar(
        title: '森林守卫',
        description: '弹珠台 · 属性塔防 · 图鉴养成',
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: <Widget>[
          _ForestHeroCard(onPlay: () => _openForest(context)),
          const SizedBox(height: 16),
          Text(
            '三大模块',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w900,
              color: AppDesignTokens.textPrimary,
            ),
          ),
          const SizedBox(height: 10),
          _ModuleChip(
            asset: WordGuardAssets.uiMarble,
            title: '弹珠台',
            subtitle: '学习产弹珠 · 抽奖得糖果/碎片',
            onTap: () => _openForest(context),
          ),
          const SizedBox(height: 10),
          _ModuleChip(
            asset: WordGuardAssets.portal,
            title: '属性塔防',
            subtitle: '五属性宠塔守门 · 战斗不弹题',
            onTap: () => _openForest(context),
          ),
          const SizedBox(height: 10),
          _ModuleChip(
            asset: WordGuardAssets.petSparkFrog,
            title: '图鉴养成',
            subtitle: '碎片合成 · 糖果升级 · 挂单交易',
            onTap: () => _openForest(context),
          ),
          const SizedBox(height: 22),
          Text(
            '社交对战（可选）',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: AppDesignTokens.textSecondary,
            ),
          ),
          const SizedBox(height: 8),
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
          const SizedBox(height: 10),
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
          const SizedBox(height: 10),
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
        ],
      ),
    );
  }

  void _openForest(BuildContext context) {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => const ForestGuardWebScreen(),
      ),
    );
  }
}

class _ForestHeroCard extends StatelessWidget {
  const _ForestHeroCard({required this.onPlay});

  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppDesignTokens.selectedSurface,
      borderRadius: BorderRadius.circular(24),
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: onPlay,
        child: Container(
          padding: const EdgeInsets.fromLTRB(18, 20, 18, 20),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: AppDesignTokens.brandGreen.withValues(alpha: 0.5),
              width: 2,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  const WordGuardSprite(
                    asset: WordGuardAssets.petSparkFrog,
                    size: 72,
                    fallbackEmoji: '🐸',
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          '森林守卫',
                          style: TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.w900,
                            color: AppDesignTokens.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '弹珠抽奖 · 塔防守门 · 图鉴养成\n游戏频道主玩法，点此直接进入',
                          style: TextStyle(
                            fontSize: 15,
                            height: 1.4,
                            fontWeight: FontWeight.w700,
                            color: AppDesignTokens.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: onPlay,
                style: FilledButton.styleFrom(
                  backgroundColor: AppDesignTokens.brandGreen,
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(52),
                  textStyle: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                child: const Text('进入森林守卫'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ModuleChip extends StatelessWidget {
  const _ModuleChip({
    required this.asset,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final String asset;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppDesignTokens.appWhite,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          child: Row(
            children: <Widget>[
              WordGuardSprite(asset: asset, size: 44, fallbackEmoji: '🌲'),
              const SizedBox(width: 12),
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
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 14,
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

class _BattleEntryCard extends StatelessWidget {
  const _BattleEntryCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppDesignTokens.appWhite,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: <Widget>[
              DecoratedBox(
                decoration: BoxDecoration(
                  color: AppDesignTokens.skyLight,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: Icon(icon, color: AppDesignTokens.primaryBlueDark),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: AppDesignTokens.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 3),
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
