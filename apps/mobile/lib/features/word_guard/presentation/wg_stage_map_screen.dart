import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/word_guard_assets.dart';
import '../domain/word_guard_collectibles.dart';
import '../domain/word_guard_stages.dart';
import 'fx/mochu_media.dart';
import 'game/wg_skin.dart';
import 'wg_loadout_screen.dart';
import 'word_guard_collectibles_provider.dart';

/// 关卡地图：6 区 × 5 关，用魔触的关卡卡贴图铺底。
class WgStageMapScreen extends ConsumerWidget {
  const WgStageMapScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final WordGuardCollectiblesState state = ref.watch(
      wordGuardCollectiblesProvider,
    );
    final int nextId = nextPlayableStageId(state.clearedStageCount);

    final WordGuardStage next = recommendedStage(state.clearedStageCount);
    return Scaffold(
      backgroundColor: WgPalette.night,
      body: WgBackdrop(
        asset: WordGuardAssets.bgMap,
        scrim: 0.16,
        child: SafeArea(
          child: Column(
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 6, 10, 4),
                child: Row(
                  children: <Widget>[
                    Material(
                      color: Colors.black38,
                      shape: const CircleBorder(),
                      child: IconButton(
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: const Icon(
                          Icons.arrow_back_rounded,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Text(
                      '关卡地图',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                        shadows: <Shadow>[
                          Shadow(color: Colors.black54, blurRadius: 3),
                        ],
                      ),
                    ),
                    const Spacer(),
                    WgCurrencyChip(kind: WgCurrency.candy, value: state.candy),
                    const SizedBox(width: 6),
                    WgCurrencyChip(kind: WgCurrency.box, value: state.boxes),
                  ],
                ),
              ),
              WgStageBriefing(
                stage: next,
                replay: state.isStageCleared(next.key),
                onPlay: () => Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) => WgLoadoutScreen(stage: next),
                  ),
                ),
              ),
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
                  itemCount: kWordGuardZones.length,
                  itemBuilder: (BuildContext context, int index) {
                    final WordGuardZone zone = kWordGuardZones[index];
                    final List<WordGuardStage> stages = kWordGuardStages
                        .where((WordGuardStage s) => s.zoneId == zone.id)
                        .toList(growable: false);
                    return _ZoneBlock(
                      zone: zone,
                      stages: stages,
                      state: state,
                      nextId: nextId,
                      onPlay: (WordGuardStage stage) {
                        Navigator.of(context).push<void>(
                          MaterialPageRoute<void>(
                            builder: (_) => WgLoadoutScreen(stage: stage),
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ZoneBlock extends StatelessWidget {
  const _ZoneBlock({
    required this.zone,
    required this.stages,
    required this.state,
    required this.nextId,
    required this.onPlay,
  });

  final WordGuardZone zone;
  final List<WordGuardStage> stages;
  final WordGuardCollectiblesState state;
  final int nextId;
  final void Function(WordGuardStage stage) onPlay;

  @override
  Widget build(BuildContext context) {
    final int clearCount = stages
        .where((WordGuardStage s) => state.isStageCleared(s.key))
        .length;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: WgPaper(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Text(
                  '第${zone.id}区 · ${zone.name}',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                    color: WgPalette.ink,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  '$clearCount/${stages.length}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: clearCount == stages.length
                        ? WgPalette.leaf
                        : WgPalette.inkSoft,
                  ),
                ),
                const Spacer(),
                Text(
                  '血量 ×${zone.hpMul.toStringAsFixed(1)}',
                  style: const TextStyle(
                    fontSize: 10,
                    color: WgPalette.inkSoft,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: <Widget>[
                for (final WordGuardStage stage in stages)
                  Expanded(
                    child: _StageCard(
                      stage: stage,
                      cleared: state.isStageCleared(stage.key),
                      unlocked: stage.id <= nextId,
                      stars: state.starsOf(stage.key),
                      onTap: () => onPlay(stage),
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

class _StageCard extends StatelessWidget {
  const _StageCard({
    required this.stage,
    required this.cleared,
    required this.unlocked,
    required this.stars,
    required this.onTap,
  });

  final WordGuardStage stage;
  final bool cleared;
  final bool unlocked;
  final int stars;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: Opacity(
        opacity: unlocked ? 1 : 0.6,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: unlocked ? onTap : null,
            child: Container(
              height: 84,
              decoration: BoxDecoration(
                color: unlocked ? WgPalette.paper : const Color(0xFFE7E2D4),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: cleared
                      ? WgPalette.leaf
                      : (unlocked ? WgPalette.border : WgPalette.line),
                  width: cleared ? 1.8 : 1.2,
                ),
                boxShadow: unlocked
                    ? const <BoxShadow>[
                        BoxShadow(
                          color: Color(0x1A000000),
                          blurRadius: 6,
                          offset: Offset(0, 3),
                        ),
                      ]
                    : null,
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  if (unlocked)
                    Text(
                      '${stage.id}',
                      style: const TextStyle(
                        fontSize: 20,
                        height: 1.0,
                        fontWeight: FontWeight.w900,
                        color: WgPalette.ink,
                      ),
                    )
                  else
                    const Icon(
                      Icons.lock_rounded,
                      size: 18,
                      color: WgPalette.inkSoft,
                    ),
                  const SizedBox(height: 3),
                  Text(
                    stage.isZoneFinal ? '首领' : '${stage.waveCount} 波',
                    style: TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.w700,
                      color: stage.isZoneFinal
                          ? WgPalette.danger
                          : WgPalette.inkSoft,
                    ),
                  ),
                  const SizedBox(height: 3),
                  WgStars(count: stars, size: 10),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class WgStageBriefing extends StatelessWidget {
  const WgStageBriefing({
    required this.stage,
    required this.replay,
    required this.onPlay,
    super.key,
  });

  final WordGuardStage stage;
  final bool replay;
  final VoidCallback onPlay;

  String get tip {
    final List<String> pool = stage.enemyPool;
    if (pool.contains('flyer')) return '飞行怪抵抗普攻，留技能打它。';
    if (pool.contains('shield')) return '盾甲虫半血前减伤，破甲后再放大招。';
    if (pool.contains('summon')) return '优先瞄准图腾，阻止它召唤小怪。';
    return '首领登场和半血时，选对词、读准词能造成更多伤害。';
  }

  @override
  Widget build(BuildContext context) {
    final String reward = replay
        ? '重刷 · 进化盒 +${stage.firstClearBoxes}'
        : '首通 · 糖果 +${stage.firstClearCandy}  碎片 +${stage.isZoneFinal ? 2 : 1}  进化盒 +${stage.firstClearBoxes}';
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: Material(
        color: WgPalette.cream,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPlay,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              children: <Widget>[
                ForestPortrait(
                  id: 'boss${stage.zoneId}_enter',
                  size: 54,
                  fallback: ClipOval(
                    child: Image.asset(
                      WordGuardAssets.bossForZone(stage.zoneId),
                      width: 54,
                      height: 54,
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '第 ${stage.id} 关 · ${stage.bossName} · ${stage.waveCount} 波',
                        style: const TextStyle(
                          color: WgPalette.ink,
                          fontSize: 14,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        tip,
                        style: const TextStyle(
                          color: WgPalette.inkSoft,
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        reward,
                        style: const TextStyle(
                          color: WgPalette.leafDark,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(
                  Icons.play_circle_fill_rounded,
                  color: WgPalette.leafDark,
                  size: 30,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
