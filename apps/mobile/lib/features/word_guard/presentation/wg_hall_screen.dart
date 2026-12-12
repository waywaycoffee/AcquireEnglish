import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../daily_review/presentation/daily_review_screen.dart';
import '../domain/word_guard_assets.dart';
import '../domain/word_guard_collectibles.dart';
import '../domain/word_guard_fx_atlas.dart';
import '../domain/word_guard_stages.dart';
import 'fx/pet_alive.dart';
import 'fx/pet_stage_frame.dart';
import 'game/wg_skin.dart';
import 'wg_pachinko_screen.dart';
import 'wg_pet_room_screen.dart';
import 'wg_shop_sheet.dart';
import 'wg_stage_map_screen.dart';
import 'word_guard_bag_sheet.dart';
import 'word_guard_collectibles_provider.dart';

/// 森林大厅：一眼看到宠物、糖果、进度，并进入闯关 / 弹珠台 / 宠物房。
class WgHallScreen extends ConsumerStatefulWidget {
  const WgHallScreen({super.key});

  @override
  ConsumerState<WgHallScreen> createState() => _WgHallScreenState();
}

class _WgHallScreenState extends ConsumerState<WgHallScreen> {
  WordGuardFxAtlas? _atlas;

  @override
  void initState() {
    super.initState();
    unawaited(_loadAtlas());
  }

  Future<void> _loadAtlas() async {
    try {
      final WordGuardFxAtlas atlas = await WordGuardFxAtlas.load();
      if (!mounted) return;
      setState(() => _atlas = atlas);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final WordGuardCollectiblesState state =
        ref.watch(wordGuardCollectiblesProvider);
    final WordGuardPetDef pet = petDef(state.equippedPet);
    final int nextStage = nextPlayableStageId(state.clearedStageCount);
    final WordGuardStage stage =
        stageOf(nextStage) ?? kWordGuardStages.first;

    void open(Widget page) {
      Navigator.of(context).push<void>(
        MaterialPageRoute<void>(builder: (_) => page),
      );
    }

    return Scaffold(
      backgroundColor: WgPalette.night,
      body: WgBackdrop(
        asset: WordGuardAssets.bgHall,
        scrim: 0.10,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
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
                    const Expanded(
                      child: Text(
                        '单词守卫森林',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                          shadows: <Shadow>[
                            Shadow(color: Colors.black54, blurRadius: 4),
                          ],
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: '背包',
                      onPressed: () => unawaited(showWordGuardBagSheet(context)),
                      icon: const Icon(
                        Icons.inventory_2_outlined,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: <Widget>[
                    WgCurrencyChip(
                      kind: WgCurrency.candy,
                      value: state.candy,
                    ),
                    WgCurrencyChip(
                      kind: WgCurrency.marble,
                      value: state.marbles,
                    ),
                    WgCurrencyChip(kind: WgCurrency.box, value: state.boxes),
                    WgCurrencyChip(
                      kind: WgCurrency.shard,
                      value: state.shards,
                    ),
                  ],
                ),
                const Spacer(),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: <Widget>[
                    GestureDetector(
                      onTap: () => open(const WgPetRoomScreen()),
                      child: SizedBox(
                        width: 132,
                        height: 132,
                        child: Stack(
                          alignment: Alignment.center,
                          children: <Widget>[
                            if (_atlas?['pet-enter'] != null)
                              IgnorePointer(
                                child: WordGuardFxSprite(
                                  anim: _atlas!['pet-enter']!,
                                  height: 132,
                                ),
                              ),
                            PetStageFrame(
                              tier: state.tierOf(pet.id),
                              baseSize: 0.82,
                              child: PetAlive(
                                breath: 1.04,
                                float: 1.6,
                                child: Image.asset(
                                  WordGuardAssets.petPortrait(pet.id),
                                  width: 104,
                                  height: 104,
                                  fit: BoxFit.contain,
                                  errorBuilder: (_, __, ___) => Text(
                                    pet.emoji,
                                    style: const TextStyle(fontSize: 54),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: WgPaper(
                        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              '${pet.name} · T${state.tierOf(pet.id)}',
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w900,
                                color: WgPalette.ink,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '已通关 ${state.clearedStageCount}/${kWordGuardStages.length} · '
                              '${state.totalStars} ★ · 伙伴 ${state.rosterSize}/${kWordGuardPets.length}',
                              style: const TextStyle(
                                fontSize: 11,
                                color: WgPalette.inkSoft,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '下一关：第${stage.id}关 · '
                              '${zoneOf(stage.zoneId).name}',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: WgPalette.leafDark,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                WgButton(
                  label: '开始闯关',
                  height: 56,
                  icon: const Icon(
                    Icons.forest_rounded,
                    color: Colors.white,
                    size: 20,
                  ),
                  onPressed: () => open(const WgStageMapScreen()),
                ),
                const SizedBox(height: 10),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: WgButton(
                        label: '弹珠台',
                        primary: false,
                        height: 48,
                        onPressed: () => open(const WgPachinkoScreen()),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: WgButton(
                        label: '宠物房',
                        primary: false,
                        height: 48,
                        onPressed: () => open(const WgPetRoomScreen()),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: WgButton(
                        label: '糖果小铺',
                        primary: false,
                        height: 44,
                        onPressed: () => showWgCandyShop(context),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: WgButton(
                        label: '去学一局',
                        primary: false,
                        height: 44,
                        onPressed: () => open(const DailyReviewScreen()),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
