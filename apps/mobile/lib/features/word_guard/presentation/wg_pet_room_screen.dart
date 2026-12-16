import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/word_guard_assets.dart';
import '../domain/word_guard_collectibles.dart';
import '../domain/word_guard_fx_atlas.dart';
import 'forest_cinema.dart';
import 'fx/mochu_media.dart';
import 'game/wg_pet_actor.dart';
import 'game/wg_skin.dart';
import 'forest_journal.dart';
import '../../home/presentation/learning_dashboard_provider.dart';
import 'word_guard_collectibles_provider.dart';

/// 宠物房：出战、升星（碎片）、进化（进化盒），演出走 atlas 动画。
class WgPetRoomScreen extends ConsumerStatefulWidget {
  const WgPetRoomScreen({super.key});

  @override
  ConsumerState<WgPetRoomScreen> createState() => _WgPetRoomScreenState();
}

class _WgPetRoomScreenState extends ConsumerState<WgPetRoomScreen> {
  ForestMoment _preview = ForestMoment.love;
  int _previewSeq = 0;
  WordGuardFxAtlas? _atlas;
  String _fxName = '';
  int _fxSeq = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final WordGuardFxAtlas atlas = await WordGuardFxAtlas.load();
      if (!mounted) return;
      setState(() => _atlas = atlas);
    } catch (_) {}
  }

  void _playFx(String name) {
    setState(() {
      _fxName = name;
      _fxSeq++;
    });
  }

  Future<void> _toast(String msg) async {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final WordGuardCollectiblesState state = ref.watch(
      wordGuardCollectiblesProvider,
    );
    final WordGuardCollectiblesNotifier notifier = ref.read(
      wordGuardCollectiblesProvider.notifier,
    );

    final history = ref.watch(learningActivityProvider);
    final today = history.today;
    final tasks = forestTasks(today);
    final claimed = state.journalDay == today.dayKey;
    final lead = state.equippedPet;
    return Scaffold(
      backgroundColor: WgPalette.night,
      body: WgBackdrop(
        asset: WordGuardAssets.bgPetRoom,
        scrim: 0.12,
        child: SafeArea(
          child: Stack(
            children: <Widget>[
              Column(
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 6, 10, 2),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Image.asset(
                        WordGuardAssets.sceneTreehouseHut,
                        height: 78,
                        width: double.infinity,
                        fit: BoxFit.cover,
                        alignment: const Alignment(0, -0.1),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 2, 10, 4),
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
                          '宠物房',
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
                        WgCurrencyChip(
                          kind: WgCurrency.box,
                          value: state.boxes,
                        ),
                        const SizedBox(width: 6),
                        WgCurrencyChip(
                          kind: WgCurrency.shard,
                          value: state.shards,
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
                      children: <Widget>[
                        Card(
                          color: WgPalette.cream,
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    if (ForestFilm.petActions.containsKey(
                                      _preview.name,
                                    ))
                                      ForestPortrait(
                                        id: '${lead.name}_${_preview.name}',
                                        size: 76,
                                        fallback: ForestFilm.byId(
                                          lead.name,
                                        ).poster(76),
                                      )
                                    else
                                      WgPetActor(
                                        petId: lead,
                                        size: 76,
                                        action: _preview.action,
                                        actionSeq: _previewSeq,
                                        showDisc: false,
                                      ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            '${petDef(lead).name} · 默契 ${state.friendship[lead.name] ?? 0}',
                                            style: const TextStyle(
                                              fontSize: 17,
                                              fontWeight: FontWeight.w900,
                                              color: WgPalette.ink,
                                            ),
                                          ),
                                          Text(
                                            '今天一起学了 ${history.todayStudyMinutes} 分钟\n跟读 ${today.shadowingCount} 次 · 收藏 ${today.savedWordCount} 词',
                                            style: const TextStyle(
                                              color: WgPalette.inkSoft,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  petTalent(lead),
                                  style: const TextStyle(
                                    color: WgPalette.leafDark,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  '每日默契 · ${tasks.length}/5  ${tasks.join(" · ")}',
                                  style: const TextStyle(color: WgPalette.ink),
                                ),
                                const SizedBox(height: 6),
                                LinearProgressIndicator(
                                  value: tasks.length / 5,
                                  color: WgPalette.leaf,
                                ),
                                const SizedBox(height: 6),
                                const Text(
                                  '任选两项 · 阅读、视听、复习各 2 分钟，跟读 3 次或收藏 3 条。每日全队领一次。',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: WgPalette.inkSoft,
                                  ),
                                ),
                                FilledButton(
                                  onPressed: claimed || tasks.length < 2
                                      ? null
                                      : () async {
                                          final msg = await notifier
                                              .claimJournal();
                                          if (!mounted) return;
                                          setState(() {
                                            _preview = ForestMoment.highFive;
                                            _previewSeq++;
                                          });
                                          await _toast(msg);
                                        },
                                  child: Text(
                                    claimed
                                        ? '已领取'
                                        : '击掌领取默契 · ${tasks.length.clamp(0, 2)}/2',
                                  ),
                                ),
                                const Divider(),
                                const Text(
                                  '动作小剧场 · 点一下和我互动',
                                  style: TextStyle(
                                    color: WgPalette.ink,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Wrap(
                                  spacing: 6,
                                  children: [
                                    for (final m in ForestMoment.values)
                                      ChoiceChip(
                                        label: Text(m.title),
                                        selected: _preview == m,
                                        onSelected: (_) => setState(() {
                                          _preview = m;
                                          _previewSeq++;
                                        }),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                        for (final WordGuardPetDef pet in kWordGuardPets)
                          _petCard(pet, state, notifier),
                      ],
                    ),
                  ),
                ],
              ),
              if (_atlas != null && _fxName.isNotEmpty)
                Positioned.fill(
                  child: IgnorePointer(child: Center(child: _fx(_atlas!))),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _fx(WordGuardFxAtlas atlas) {
    final WordGuardFxAnim? anim = atlas[_fxName];
    if (anim == null) return const SizedBox.shrink();
    return WordGuardFxSprite(
      key: ValueKey<int>(_fxSeq),
      anim: anim,
      height: 180,
      repeat: false,
    );
  }

  Widget _petCard(
    WordGuardPetDef pet,
    WordGuardCollectiblesState state,
    WordGuardCollectiblesNotifier notifier,
  ) {
    final bool owned = state.isPetUnlocked(pet.id);
    final bool equipped = state.equippedPet == pet.id;
    final int tier = state.tierOf(pet.id);
    final int stars = state.starOfPet(pet.id);
    final int level = state.teamLevel;
    final stats = state.profileFor(pet.id);
    final next = tier < 3
        ? state
              .copyWith(petTiers: {...state.petTiers, pet.id.name: tier + 1})
              .profileFor(pet.id)
        : null;
    final int evolveCost = WordGuardCollectiblesNotifier.evolutionCost(tier);
    final int evolveShardCost =
        WordGuardCollectiblesNotifier.evolutionShardCost(tier);
    final String tierLabel = switch (tier) {
      1 => 'T1 幼年',
      2 => 'T2 进化',
      _ => 'T3 终极',
    };

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      // 不用 ui_panel_petcard 贴图：那是一张成品卡面插画（自带猫和空白条），
      // 当底图会把内容压在插画上。这里改成干净的羊皮纸底板。
      child: Container(
        decoration: BoxDecoration(
          color: owned ? const Color(0xF7FFFBF0) : const Color(0xE6E8DFC9),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: const Color(0x339C845A)),
          boxShadow: const <BoxShadow>[
            BoxShadow(
              color: Color(0x33000000),
              blurRadius: 12,
              offset: Offset(0, 4),
            ),
          ],
        ),
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            InkWell(
              onTap: () => openForestCinema(context, initial: pet.id.name),
              child: Column(
                children: <Widget>[
                  ForestPortrait(
                    id: pet.id.name,
                    size: 84,
                    fallback: WgPetActor(
                      petId: pet.id,
                      size: 84,
                      halo: equipped,
                      animateIdle: false,
                    ),
                  ),
                  const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(
                        Icons.play_circle_fill_rounded,
                        size: 16,
                        color: WgPalette.leafDark,
                      ),
                      Text(
                        ' 看动作',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: WgPalette.leafDark,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Text(
                        pet.name,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                          color: WgPalette.ink,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Image.asset(
                        WordGuardAssets.petElementIcon(pet.id),
                        width: 16,
                        height: 16,
                        filterQuality: FilterQuality.medium,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        tierLabel,
                        style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: WgPalette.leafDark,
                        ),
                      ),
                      const SizedBox(width: 6),
                      WgStars(count: stars, size: 13),
                      if (equipped) ...<Widget>[
                        const SizedBox(width: 6),
                        const Icon(
                          Icons.verified_rounded,
                          size: 15,
                          color: WgPalette.leaf,
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 3),
                  if (owned && next != null)
                    Text(
                      '进化后  攻击 ${next.atk} · 生命 ${next.hp} · 护甲 ${next.armor}',
                      style: const TextStyle(
                        color: WgPalette.leaf,
                        fontSize: 11,
                      ),
                    ),
                  Text(
                    owned
                        ? 'Lv.$level · 攻击 ${stats.atk} · 生命 ${stats.hp} · 护甲 ${stats.armor}'
                        : '未解锁 · 需要 ${pet.shardCost} 碎片',
                    style: const TextStyle(
                      fontSize: 11,
                      color: WgPalette.inkSoft,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: <Widget>[
                      if (!owned)
                        WgButton(
                          label: '${pet.shardCost} 碎片兑换',
                          height: 34,
                          enabled: state.shards >= pet.shardCost,
                          onPressed: () async {
                            final WordGuardEarnResult r = await notifier
                                .unlockPetWithShards(pet.id);
                            _playFx('egg-hatch');
                            await _toast(r.message);
                          },
                        )
                      else ...<Widget>[
                        WgButton(
                          label: equipped ? '出战中' : '出战',
                          height: 34,
                          primary: !equipped,
                          enabled: !equipped,
                          onPressed: () async {
                            await notifier.equipPet(pet.id);
                            _playFx('pet-enter');
                            await _toast('${pet.name} 已出战');
                          },
                        ),
                        WgButton(
                          label: '升星 10碎片',
                          height: 34,
                          primary: false,
                          enabled: stars < 2 && state.shards >= 10,
                          onPressed: () async {
                            final WordGuardEarnResult r = await notifier
                                .starUpPet(pet.id);
                            if (r.shardDelta >= 0 && r.message.contains('成功')) {
                              _playFx('star-up');
                            }
                            await _toast(r.message);
                          },
                        ),
                        WgButton(
                          label: tier >= 3
                              ? '已满阶'
                              : '进化 $evolveShardCost碎片+$evolveCost盒',
                          height: 34,
                          primary: false,
                          enabled:
                              tier < 3 &&
                              state.boxes >= evolveCost &&
                              state.shards >= evolveShardCost,
                          onPressed: () async {
                            final WordGuardEvolutionOutcome out = await notifier
                                .evolvePet(pet.id);
                            if (out.ok) {
                              _playFx('evolve');
                              await _toast(
                                '${pet.name} 进化到 T${out.toTier} · '
                                '攻击 ${out.atkBefore}→${out.atkAfter}',
                              );
                            } else {
                              await _toast(out.message);
                            }
                          },
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
