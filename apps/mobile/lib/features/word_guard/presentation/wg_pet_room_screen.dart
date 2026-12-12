import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/word_guard_assets.dart';
import '../domain/word_guard_collectibles.dart';
import '../domain/word_guard_fx_atlas.dart';
import 'game/wg_pet_actor.dart';
import 'game/wg_skin.dart';
import 'word_guard_collectibles_provider.dart';

/// 宠物房：出战、升星（碎片）、进化（进化盒），演出走 atlas 动画。
class WgPetRoomScreen extends ConsumerStatefulWidget {
  const WgPetRoomScreen({super.key});

  @override
  ConsumerState<WgPetRoomScreen> createState() => _WgPetRoomScreenState();
}

class _WgPetRoomScreenState extends ConsumerState<WgPetRoomScreen> {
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

  int _levelOf(WordGuardCollectiblesState s) =>
      (s.lifetimeCandy ~/ 30).clamp(1, 8);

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
    final WordGuardCollectiblesState state =
        ref.watch(wordGuardCollectiblesProvider);
    final WordGuardCollectiblesNotifier notifier =
        ref.read(wordGuardCollectiblesProvider.notifier);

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
                        for (final WordGuardPetDef pet in kWordGuardPets)
                          _petCard(pet, state, notifier),
                      ],
                    ),
                  ),
                ],
              ),
              if (_atlas != null && _fxName.isNotEmpty)
                Positioned.fill(
                  child: IgnorePointer(
                    child: Center(child: _fx(_atlas!)),
                  ),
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
    final int level = _levelOf(state);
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
            WgPetActor(
              petId: pet.id,
              size: 84,
              halo: equipped,
              autoMood: owned,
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
                  Text(
                    owned
                        ? 'Lv.$level · 攻击 ${pet.baseAtk + level * 2 + stars * 6} · 生命 ${pet.baseHp + level * 4}'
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
                            final WordGuardEarnResult r =
                                await notifier.unlockPetWithShards(pet.id);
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
                            final WordGuardEarnResult r =
                                await notifier.starUpPet(pet.id);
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
                          enabled: tier < 3 &&
                              state.boxes >= evolveCost &&
                              state.shards >= evolveShardCost,
                          onPressed: () async {
                            final WordGuardEvolutionOutcome out =
                                await notifier.evolvePet(pet.id);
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
