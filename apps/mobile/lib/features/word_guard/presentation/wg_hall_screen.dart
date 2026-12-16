import '../domain/forest_team.dart';
import 'wg_loadout_screen.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../daily_review/presentation/daily_review_screen.dart';
import '../../navigation/presentation/navigation_destination.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../domain/wg_rotating_games.dart';
import '../domain/word_guard_assets.dart';
import '../domain/word_guard_collectibles.dart';
import '../domain/word_guard_stages.dart';
import 'forest_cinema.dart';
import 'fx/mochu_media.dart';
import 'game/wg_pet_actor.dart';
import 'game/wg_skin.dart';
import 'wg_pachinko_screen.dart';
import 'wg_pet_room_screen.dart';
import 'wg_rotating_game_screen.dart';
import 'wg_shop_sheet.dart';
import 'wg_stage_map_screen.dart';
import 'word_guard_bag_sheet.dart';
import 'word_guard_collectibles_provider.dart';

/// 森林大厅：宠物、进度、四个玩法入口。
class WgHallScreen extends ConsumerStatefulWidget {
  const WgHallScreen({this.asModule = false, super.key});

  /// Bottom-bar「玩玩」落地：保留 ShellTabBar，不显示返回键。
  final bool asModule;

  @override
  ConsumerState<WgHallScreen> createState() => _WgHallScreenState();
}

class _WgHallScreenState extends ConsumerState<WgHallScreen> {
  @override
  Widget build(BuildContext context) {
    final WordGuardCollectiblesState state = ref.watch(
      wordGuardCollectiblesProvider,
    );
    final WordGuardPetDef pet = petDef(state.equippedPet);
    final bool complete = state.canSurvive;
    final stage = recommendedStage(state.campaignWins);

    void open(Widget page) {
      Navigator.of(
        context,
      ).push<void>(MaterialPageRoute<void>(builder: (_) => page));
    }

    final Widget hall = WgBackdrop(
      asset: WordGuardAssets.bgHall,
      scrim: 0.12,
      child: SafeArea(
        bottom: !widget.asModule,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _Header(
                showBack: !widget.asModule,
                onBack: () => Navigator.of(context).maybePop(),
                onBag: () => unawaited(showWordGuardBagSheet(context)),
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Stack(
                  alignment: Alignment.center,
                  children: <Widget>[
                    Image.asset(
                      WordGuardAssets.sceneForestGate,
                      height: 82,
                      width: double.infinity,
                      fit: BoxFit.cover,
                      alignment: const Alignment(0, -.15),
                    ),
                    Positioned(
                      right: 10,
                      child: GestureDetector(
                        onTap: () => openForestCinema(
                          context,
                          initial: 'boss${stage.zoneId}',
                        ),
                        child: Semantics(
                          button: true,
                          label: '查看${stage.bossName}的动作',
                          child: ForestPortrait(
                            id: 'boss${stage.zoneId}',
                            size: 72,
                            fallback: ForestFilm.byId(
                              'boss${stage.zoneId}',
                            ).poster(72),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 10,
                      bottom: 6,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          for (final String id in forestPreview(stage).take(3))
                            GestureDetector(
                              onTap: () =>
                                  openForestCinema(context, initial: id),
                              child: Semantics(
                                button: true,
                                label: ForestFilm.byId(id).title,
                                child: ForestPortrait(
                                  id: id,
                                  size: 48,
                                  fallback: ForestFilm.byId(id).poster(48),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: <Widget>[
                    WgCurrencyChip(kind: WgCurrency.candy, value: state.candy),
                    const SizedBox(width: 6),
                    WgCurrencyChip(
                      kind: WgCurrency.marble,
                      value: state.marbles,
                    ),
                    const SizedBox(width: 6),
                    WgCurrencyChip(kind: WgCurrency.box, value: state.boxes),
                    const SizedBox(width: 6),
                    WgCurrencyChip(kind: WgCurrency.shard, value: state.shards),
                  ],
                ),
              ),
              Expanded(
                child: Center(
                  child: SingleChildScrollView(
                    child: WgPanel(
                      padding: const EdgeInsets.fromLTRB(18, 20, 18, 16),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          _HallPet(
                            petId: pet.id,
                            onOpen: () => open(const WgPetRoomScreen()),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            pet.name,
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                              color: WgPalette.ink,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'T${state.tierOf(pet.id)} · Lv.'
                            '${(state.lifetimeCandy ~/ 30).clamp(1, 8)} · '
                            '${state.starOfPet(pet.id)} 星',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: WgPalette.inkSoft,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: <Widget>[
                              _Stat(
                                label: '已通关',
                                value: '${state.campaignWins}/30',
                              ),
                              _Stat(
                                label: '星级',
                                value: '${state.totalStars} ★',
                              ),
                              _Stat(
                                label: '伙伴',
                                value:
                                    '${state.rosterSize}/${kWordGuardPets.length}',
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: WgPalette.cream,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: WgPalette.line),
                            ),
                            child: Text(
                              complete
                                  ? '今日首领 · 第 ${stage.id} 关 ${stage.bossName}\n今日无尽最佳 ${state.bestOn(DateTime.now())} 波'
                                  : '下一关 · 第 ${stage.id} 关 '
                                        '${zoneOf(stage.zoneId).name} · '
                                        '${stage.waveCount} 波',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: WgPalette.leafDark,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  for (final WgRotatingGame game in kWgRotatingGames) ...[
                    if (game != kWgRotatingGames.first)
                      const SizedBox(width: 10),
                    Expanded(
                      child: _RotatingGameCard(
                        game: game,
                        onOpen: () => open(WgRotatingGameScreen(game: game)),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: WgButton(
                      label: complete ? '自选关卡' : '开始闯关',
                      height: 56,
                      icon: const Icon(Icons.forest_rounded),
                      onPressed: () => open(const WgStageMapScreen()),
                    ),
                  ),
                  if (complete) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: WgButton(
                        label: '每日无尽',
                        height: 56,
                        icon: const Icon(Icons.all_inclusive),
                        onPressed: () => openTodayBattle(
                          context,
                          ref,
                          recommendedStage(kWordGuardStages.length),
                          endless: true,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: <Widget>[
                  Expanded(
                    child: _Tile(
                      icon: Icons.radio_button_checked_rounded,
                      label: '弹珠台',
                      onTap: () => open(const WgPachinkoScreen()),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _Tile(
                      icon: Icons.pets_rounded,
                      label: '宠物房',
                      onTap: () => open(const WgPetRoomScreen()),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _Tile(
                      icon: Icons.storefront_rounded,
                      label: '小铺',
                      onTap: () => showWgCandyShop(context),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _Tile(
                      icon: Icons.menu_book_rounded,
                      label: '去学习',
                      onTap: () => open(const DailyReviewScreen()),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );

    if (widget.asModule) {
      return PadScaffold(
        currentDestination: AppNavDestination.battle,
        showContinueLearning: false,
        backgroundColor: WgPalette.night,
        body: hall,
      );
    }
    return Scaffold(backgroundColor: WgPalette.night, body: hall);
  }
}

/// Keep both games accessible on non-featured days.
class _RotatingGameCard extends StatelessWidget {
  const _RotatingGameCard({required this.game, required this.onOpen});
  final WgRotatingGame game;
  final VoidCallback onOpen;
  @override
  Widget build(BuildContext context) {
    final bool runner = game.id == 'kupao_forest';
    return Material(
      clipBehavior: Clip.antiAlias,
      color: WgPalette.leafDark,
      borderRadius: BorderRadius.circular(16),
      child: Ink(
        height: 74,
        decoration: BoxDecoration(
          image: DecorationImage(
            image: AssetImage(
              runner
                  ? 'assets/webview/kupao_forest/moon.webp'
                  : WordGuardAssets.bgMap,
            ),
            fit: BoxFit.cover,
            alignment: const Alignment(0, -.45),
          ),
        ),
        child: Ink(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xE6083026), Color(0x66062022)],
            ),
          ),
          child: InkWell(
            onTap: onOpen,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  Expanded(
                    child: FittedBox(
                      alignment: Alignment.centerLeft,
                      fit: BoxFit.scaleDown,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            game.title,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w900,
                              color: Colors.white,
                            ),
                          ),
                          Text(
                            game == wgRotatingGameForDay()
                                ? '今日推荐'
                                : runner
                                ? '滑动穿词门'
                                : '跳跃选单词',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFFFFE49A),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const Icon(
                    Icons.play_circle_fill_rounded,
                    color: Color(0xFFAAFFD2),
                    size: 27,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 大厅主宠：循环展示当前动作，重复点击回到招呼动作。
class _HallPet extends StatefulWidget {
  const _HallPet({required this.petId, required this.onOpen});

  final WordGuardPetId petId;
  final VoidCallback onOpen;

  @override
  State<_HallPet> createState() => _HallPetState();
}

class _HallPetState extends State<_HallPet> {
  String _clip = '';

  @override
  Widget build(BuildContext context) {
    final String id = widget.petId.name;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        GestureDetector(
          key: const ValueKey<String>('door-pet-play'),
          onTap: widget.onOpen,
          child: Semantics(
            button: true,
            label: '打开宠物房',
            child: SizedBox.square(
              dimension: 150,
              child: ForestPortrait(
                id: _clip.isEmpty ? id : '${id}_$_clip',
                size: 150,
                fallback: WgPetActor(
                  petId: widget.petId,
                  size: 150,
                  halo: true,
                  animateIdle: false,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 6,
          runSpacing: 5,
          children: <Widget>[
            for (final (String clip, IconData icon, String label)
                in const <(String, IconData, String)>[
                  ('love', Icons.favorite_rounded, '逗它玩'),
                  ('eat', Icons.restaurant_rounded, '进食'),
                  ('sleep', Icons.nightlight_round, '让它休息'),
                  ('attack', Icons.flash_on_rounded, '攻击'),
                ])
              _PetChip(
                icon: icon,
                label: label,
                onTap: () => setState(() => _clip = _clip == clip ? '' : clip),
              ),
          ],
        ),
      ],
    );
  }
}

class _PetChip extends StatelessWidget {
  const _PetChip({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: WgPalette.cream,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: WgPalette.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, size: 14, color: WgPalette.leafDark),
              const SizedBox(width: 4),
              Text(
                label,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: WgPalette.ink,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.onBack,
    required this.onBag,
    this.showBack = true,
  });

  final VoidCallback onBack;
  final VoidCallback onBag;
  final bool showBack;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        if (showBack)
          Material(
            color: Colors.black.withValues(alpha: 0.35),
            shape: const CircleBorder(),
            child: IconButton(
              onPressed: onBack,
              icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
            ),
          )
        else
          const SizedBox(width: 48),
        const SizedBox(width: 8),
        const Expanded(
          child: Text(
            '森林守卫',
            style: TextStyle(
              color: Colors.white,
              fontSize: 22,
              fontWeight: FontWeight.w900,
              shadows: <Shadow>[Shadow(color: Colors.black54, blurRadius: 4)],
            ),
          ),
        ),
        IconButton(
          tooltip: '动作图鉴',
          icon: const Icon(Icons.movie_filter_rounded, color: Colors.white),
          onPressed: () => openForestCinema(context),
        ),
        Material(
          color: Colors.black.withValues(alpha: 0.35),
          shape: const CircleBorder(),
          child: IconButton(
            tooltip: '背包',
            onPressed: onBag,
            icon: const Icon(Icons.inventory_2_outlined, color: Colors.white),
          ),
        ),
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        Text(
          value,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w900,
            color: WgPalette.ink,
          ),
        ),
        const SizedBox(height: 1),
        Text(
          label,
          style: const TextStyle(fontSize: 11, color: WgPalette.inkSoft),
        ),
      ],
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: WgPalette.paper,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          height: 64,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: WgPalette.border),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Icon(icon, size: 22, color: WgPalette.leafDark),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: WgPalette.ink,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
