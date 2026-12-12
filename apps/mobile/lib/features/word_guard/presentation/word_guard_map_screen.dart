import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';
import '../../navigation/presentation/navigation_destination.dart';
import '../domain/word_guard_collectibles.dart';
import '../domain/word_guard_stages.dart';
import 'forest_guard_web_screen.dart';
import 'word_guard_bag_sheet.dart';
import 'word_guard_collectibles_provider.dart';
import 'word_guard_play_screen.dart';

/// 森林地图：6 区 × 5 关，只展示与推进关卡，不做配装教学。
class WordGuardMapScreen extends ConsumerWidget {
  const WordGuardMapScreen({this.asRail = false, super.key});

  /// 作为左侧栏一级页面时套 PadScaffold，保留侧栏。
  final bool asRail;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final WordGuardCollectiblesState state =
        ref.watch(wordGuardCollectiblesProvider);
    final int nextId = nextPlayableStageId(state.clearedStageCount);
    final Widget content = ListView(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 28),
      children: <Widget>[
        _AssetStrip(state: state),
        const SizedBox(height: 14),
        for (final WordGuardZone zone in kWordGuardZones)
          _ZoneCard(
            zone: zone,
            stages: kWordGuardStages
                .where((WordGuardStage s) => s.zoneId == zone.id)
                .toList(growable: false),
            cleared: state.clearedStageIds,
            nextId: nextId,
            onPlay: (WordGuardStage stage) {
              Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (_) => WordGuardPlayScreen(stage: stage),
                ),
              );
            },
          ),
      ],
    );

    void openPegboard() {
      Navigator.of(context).push<void>(
        MaterialPageRoute<void>(builder: (_) => const ForestGuardWebScreen()),
      );
    }

    if (asRail) {
      return PadScaffold(
        currentDestination: AppNavDestination.battle,
        showContinueLearning: false,
        topBar: PadTopBar(
          title: '单词守卫森林',
          description: '6 区 30 关 · 听音辨词守屏障 · 首领六题放大招',
          actions: <Widget>[
            IconButton(
              tooltip: '弹珠台与图鉴',
              onPressed: openPegboard,
              icon: const Icon(Icons.casino_outlined),
            ),
            IconButton(
              tooltip: '森林背包',
              onPressed: () => unawaited(showWordGuardBagSheet(context)),
              icon: const Icon(Icons.inventory_2_outlined),
            ),
          ],
        ),
        body: content,
      );
    }

    return Scaffold(
      backgroundColor: AppDesignTokens.softWhite,
      appBar: AppBar(
        backgroundColor: AppDesignTokens.softWhite,
        foregroundColor: AppDesignTokens.textPrimary,
        elevation: 0,
        title: const Text(
          '单词守卫森林',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: <Widget>[
          IconButton(
            tooltip: '弹珠台与图鉴',
            onPressed: openPegboard,
            icon: const Icon(Icons.casino_outlined),
          ),
          IconButton(
            tooltip: '森林背包',
            onPressed: () => unawaited(showWordGuardBagSheet(context)),
            icon: const Icon(Icons.inventory_2_outlined),
          ),
        ],
      ),
      body: content,
    );
  }
}

class _AssetStrip extends StatelessWidget {
  const _AssetStrip({required this.state});

  final WordGuardCollectiblesState state;

  @override
  Widget build(BuildContext context) {
    Widget chip(String emoji, String label, String value) {
      return Expanded(
        child: Container(
          margin: const EdgeInsets.only(right: 8),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: AppDesignTokens.appWhite,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppDesignTokens.borderGray),
          ),
          child: Row(
            children: <Widget>[
              Text(emoji, style: const TextStyle(fontSize: 15)),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  '$label $value',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: AppDesignTokens.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Row(
      children: <Widget>[
        chip('🍬', '糖果', '${state.candy}'),
        chip('✨', '碎片', '${state.shards}'),
        chip('🛡', '护盾',
            '${state.itemCount(WordGuardItemId.shieldCharm)}'),
      ],
    );
  }
}

class _ZoneCard extends StatelessWidget {
  const _ZoneCard({
    required this.zone,
    required this.stages,
    required this.cleared,
    required this.nextId,
    required this.onPlay,
  });

  final WordGuardZone zone;
  final List<WordGuardStage> stages;
  final Set<String> cleared;
  final int nextId;
  final void Function(WordGuardStage stage) onPlay;

  @override
  Widget build(BuildContext context) {
    final int clearCount =
        stages.where((WordGuardStage s) => cleared.contains(s.key)).length;
    final bool zoneDone = clearCount == stages.length;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppDesignTokens.borderGray),
        boxShadow: AppDesignTokens.toyCardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(
                '第${zone.id}区 · ${zone.name}',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w900,
                  color: AppDesignTokens.textPrimary,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '$clearCount/${stages.length}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: zoneDone
                      ? AppDesignTokens.brandGreen
                      : AppDesignTokens.textSecondary,
                ),
              ),
              const Spacer(),
              if (zone.unlocks.isNotEmpty)
                Text(
                  '解锁 ${zone.unlocks.join(' / ')}',
                  style: TextStyle(
                    fontSize: 11,
                    color: AppDesignTokens.textSecondary,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              for (final WordGuardStage stage in stages)
                Expanded(
                  child: _StageNode(
                    stage: stage,
                    cleared: cleared.contains(stage.key),
                    unlocked: stage.id <= nextId,
                    onTap: () => onPlay(stage),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StageNode extends StatelessWidget {
  const _StageNode({
    required this.stage,
    required this.cleared,
    required this.unlocked,
    required this.onTap,
  });

  final WordGuardStage stage;
  final bool cleared;
  final bool unlocked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Color bg = cleared
        ? AppDesignTokens.successSoft
        : unlocked
            ? AppDesignTokens.softGray
            : AppDesignTokens.softGray.withValues(alpha: 0.55);
    final Color fg = cleared
        ? AppDesignTokens.brandGreen
        : unlocked
            ? AppDesignTokens.textPrimary
            : AppDesignTokens.textSecondary;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: unlocked ? onTap : null,
          child: Container(
            height: 62,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: unlocked
                    ? AppDesignTokens.borderGray
                    : AppDesignTokens.borderGray.withValues(alpha: 0.5),
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Text(
                  cleared ? '✓' : (unlocked ? '${stage.id}' : '🔒'),
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                    color: fg,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  stage.isZoneFinal ? '首领' : '${stage.waveCount}波',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: fg,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
