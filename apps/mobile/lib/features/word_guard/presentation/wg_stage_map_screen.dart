import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/word_guard_assets.dart';
import '../../authentication/presentation/account_storage.dart';
import '../../daily_review/data/missed_review_book.dart';
import '../../daily_review/domain/daily_review.dart';
import '../../daily_review/presentation/daily_review_provider.dart';
import '../../words/domain/syllabus_book.dart';
import '../../words/presentation/syllabus_books_provider.dart';
import '../domain/daily_word_tide.dart';
import 'wg_rush_battle_screen.dart';
import '../domain/word_guard_collectibles.dart';
import '../domain/word_guard_stages.dart';
import '../domain/forest_team.dart';
import '../domain/wg_stage_tier.dart';
import 'fx/mochu_media.dart';
import 'game/wg_skin.dart';
import 'wg_loadout_screen.dart';
import 'word_guard_collectibles_provider.dart';

/// 关卡地图：6 区 × 5 关，用魔触的关卡卡贴图铺底。
///
/// 同一张地图可切三档难度：普通 →（该关 3 星）困难 →（困难 3 星）噩梦。
class WgStageMapScreen extends ConsumerStatefulWidget {
  const WgStageMapScreen({super.key});

  @override
  ConsumerState<WgStageMapScreen> createState() => _WgStageMapScreenState();
}

class _WgStageMapScreenState extends ConsumerState<WgStageMapScreen> {
  WgStageTier _tier = WgStageTier.normal;
  bool _openingTide = false;

  Future<void> _openTide() async {
    if (_openingTide) return;
    _openingTide = true;
    try {
      final account = ref.read(studyAccountProvider);
      final now = ref.read(reviewClockProvider)();
      final tide = await ref.read(wordGuardCollectiblesProvider.notifier).openTide(
        reviewDayKey(now),
        () => DailyWordTide.create(
          now,
          ref.read(reviewSourcesProvider),
          ref.read(dailyReviewProvider),
          MissedReviewBook(account: account).keys(),
          learned: <String>{
            for (final book in ref.read(syllabusBooksProvider).learnedByBook.entries)
              for (final word in book.value) syllabusReviewKey(book.key, word),
          },
        ),
      );
      if (!mounted || account != ref.read(studyAccountProvider)) return;
      if (tide == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('复习词不足 10 个，先去学习更多单词吧')),
        );
        return;
      }
      await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => WgRushBattleScreen(stage: tideStage,
          forcedDeck: tide.cards, tideDay: tide.day, bookTitle: '每日词潮'),
      ));
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('每日词潮暂时不可用，请稍后再试')),
      );
    } finally {
      _openingTide = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final WordGuardCollectiblesState state = ref.watch(
      wordGuardCollectiblesProvider,
    );
    final int nextId = nextPlayableStageId(state.campaignWins);
    final WordGuardStage nextStage = stageOf(nextId)!;

    // 顶部简报：当前档位里第一个还没 3 星的已解锁关卡，没有就回到下一关。
    final WordGuardStage briefingStage =
        _briefingStage(state, nextId, nextStage, _tier);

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
              TextButton.icon(
                onPressed: _openTide,
                icon: const Icon(Icons.waves, color: Colors.white),
                label: const Text('每日词潮 · 普通 3 波 · 首通 +1 弹珠',
                  style: TextStyle(color: Colors.white)),
              ),
              _TierSwitcher(
                tier: _tier,
                onChanged: (WgStageTier t) => setState(() => _tier = t),
              ),
              WgStageBriefing(
                stage: briefingStage,
                tier: _tier,
                replay: state.isStageCleared(briefingStage.key),
                onPlay: () =>
                    openTodayBattle(context, ref, briefingStage, tier: _tier),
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
                      tier: _tier,
                      onPlay: (WordGuardStage stage) => openTodayBattle(
                        context,
                        ref,
                        stage,
                        tier: _tier,
                      ),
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

  WordGuardStage _briefingStage(
    WordGuardCollectiblesState state,
    int nextId,
    WordGuardStage nextStage,
    WgStageTier tier,
  ) {
    if (tier == WgStageTier.normal) return nextStage;
    for (final WordGuardStage stage in kWordGuardStages) {
      if (!_unlocked(state, stage, nextId, tier)) continue;
      if (_stars(state, stage, tier) < 3) return stage;
    }
    return nextStage;
  }
}

int _stars(
  WordGuardCollectiblesState state,
  WordGuardStage stage,
  WgStageTier tier,
) => state.starsOf(tier.starKeyFor(stage.key));

bool _unlocked(
  WordGuardCollectiblesState state,
  WordGuardStage stage,
  int nextId,
  WgStageTier tier,
) {
  if (tier == WgStageTier.normal) return stage.id <= nextId;
  return wgTierUnlocked(
    tier: tier,
    normalStars: state.starsOf(stage.key),
    hardStars: state.starsOf(WgStageTier.hard.starKeyFor(stage.key)),
  );
}

class _TierSwitcher extends StatelessWidget {
  const _TierSwitcher({required this.tier, required this.onChanged});

  final WgStageTier tier;
  final ValueChanged<WgStageTier> onChanged;

  static const Map<WgStageTier, String> _hint = <WgStageTier, String>{
    WgStageTier.normal: '一次通关得 ★；★ 以上的成绩按左上角星级条件结算。',
    WgStageTier.hard: '需要该关普通 3 ★ 解锁：怪更硬、更快、更多，漏怪扣血更重。',
    WgStageTier.nightmare: '需要该关困难 3 ★ 解锁：屏障更薄，怪的血量、移速、数量再上一档。',
  };

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: const Color(0x66000000),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: <Widget>[
                for (final WgStageTier t in WgStageTier.values)
                  Expanded(
                    child: GestureDetector(
                      onTap: () => onChanged(t),
                      behavior: HitTestBehavior.opaque,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        decoration: BoxDecoration(
                          color: t == tier
                              ? WgPalette.cream
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          t == WgStageTier.normal
                              ? t.label
                              : '${t.label} ${_tierShape(t)}',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w900,
                            color: t == tier
                                ? WgPalette.ink
                                : Colors.white70,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          Text(
            _hint[tier] ?? '',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              shadows: <Shadow>[Shadow(color: Colors.black54, blurRadius: 2)],
            ),
          ),
          if (tier != WgStageTier.normal) ...<Widget>[
            const SizedBox(height: 2),
            Text(
              WgStarRules.summary,
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 10,
                shadows: <Shadow>[Shadow(color: Colors.black54, blurRadius: 2)],
              ),
            ),
          ],
        ],
      ),
    );
  }

  static String _tierShape(WgStageTier t) {
    final WgTierRules r = rulesOfTier(t);
    final int pct = ((r.hpMul - 1) * 100).round();
    return '血量+$pct%';
  }
}

class _ZoneBlock extends StatelessWidget {
  const _ZoneBlock({
    required this.zone,
    required this.stages,
    required this.state,
    required this.nextId,
    required this.tier,
    required this.onPlay,
  });

  final WordGuardZone zone;
  final List<WordGuardStage> stages;
  final WordGuardCollectiblesState state;
  final int nextId;
  final WgStageTier tier;
  final void Function(WordGuardStage stage) onPlay;

  @override
  Widget build(BuildContext context) {
    final int clearCount = stages
        .where((WordGuardStage s) => _stars(state, s, tier) > 0)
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
                  zone.id >= 4 ? '红圈蓄力 · 优先集火' : '血量随队伍调整',
                  style: const TextStyle(fontSize: 10, color: WgPalette.inkSoft),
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
                      cleared: _stars(state, stage, tier) > 0,
                      unlocked: _unlocked(state, stage, nextId, tier),
                      stars: _stars(state, stage, tier),
                      tier: tier,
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
    required this.tier,
    required this.onTap,
  });

  final WordGuardStage stage;
  final bool cleared;
  final bool unlocked;
  final int stars;
  final WgStageTier tier;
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
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: <Widget>[
                        Text(
                          '${stage.id}',
                          style: const TextStyle(
                            fontSize: 20,
                            height: 1.0,
                            fontWeight: FontWeight.w900,
                            color: WgPalette.ink,
                          ),
                        ),
                        if (tier != WgStageTier.normal)
                          Padding(
                            padding: const EdgeInsets.only(left: 2),
                            child: Text(
                              tier.badge,
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.w900,
                                color: tier == WgStageTier.nightmare
                                    ? WgPalette.danger
                                    : WgPalette.inkSoft,
                              ),
                            ),
                          ),
                      ],
                    )
                  else
                    const Icon(
                      Icons.lock_rounded,
                      size: 18,
                      color: WgPalette.inkSoft,
                    ),
                  const SizedBox(height: 3),
                  Text(
                    !unlocked
                        ? (tier == WgStageTier.hard ? '普通 3★' : '困难 3★')
                        : (stage.isZoneFinal ? '首领' : '${stage.waveCount} 波'),
                    style: TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.w700,
                      color: stage.isZoneFinal && unlocked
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
    this.tier = WgStageTier.normal,
    super.key,
  });

  final WordGuardStage stage;
  final WgStageTier tier;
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
    final String tierTag = tier == WgStageTier.normal ? '' : ' · ${tier.label}';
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
                        '第 ${stage.id} 关$tierTag · ${stage.bossName} · ${stage.waveCount} 波',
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
