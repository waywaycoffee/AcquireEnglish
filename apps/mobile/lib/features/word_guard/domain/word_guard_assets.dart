import 'word_guard_collectibles.dart';

/// Flutter asset paths for Word Guard Forest art pack.
/// Files live under `apps/mobile/assets/word_guard/`.
class WordGuardAssets {
  WordGuardAssets._();

  static const String petFrogGuardIcon =
      'assets/word_guard/pet_frog_guard_icon_512.webp';
  static const String petFrogGuardPortrait =
      'assets/word_guard/pet_frog_guard_portrait_1024.webp';
  static const String petFrogGuardFull =
      'assets/word_guard/pet_frog_guard_full_1024.webp';

  static const String petMushroomScoutIcon =
      'assets/word_guard/pet_mushroom_scout_icon_512.webp';
  static const String petMushroomScoutPortrait =
      'assets/word_guard/pet_mushroom_scout_portrait_1024.webp';
  static const String petMushroomScoutFull =
      'assets/word_guard/pet_mushroom_scout_full_1024.webp';

  static const String petCatFrostIcon =
      'assets/word_guard/pet_cat_frost_icon_512.webp';
  static const String petCatFrostPortrait =
      'assets/word_guard/pet_cat_frost_portrait_1024.webp';
  static const String petCatFrostFull =
      'assets/word_guard/pet_cat_frost_full_1024.webp';

  static const String petWormFlameIcon =
      'assets/word_guard/pet_worm_flame_icon_512.webp';
  static const String petWormFlamePortrait =
      'assets/word_guard/pet_worm_flame_portrait_1024.webp';
  static const String petWormFlameFull =
      'assets/word_guard/pet_worm_flame_full_1024.webp';

  static const String petFoxWindIcon =
      'assets/word_guard/pet_fox_wind_icon_512.webp';
  static const String petFoxWindPortrait =
      'assets/word_guard/pet_fox_wind_portrait_1024.webp';
  static const String petFoxWindFull =
      'assets/word_guard/pet_fox_wind_full_1024.webp';

  static const String petFrogCandyIcon =
      'assets/word_guard/pet_frog_candy_icon_512.webp';
  static const String petFrogCandyPortrait =
      'assets/word_guard/pet_frog_candy_portrait_1024.webp';
  static const String petFrogCandyFull =
      'assets/word_guard/pet_frog_candy_full_1024.webp';

  static const String enemyBatTypoIcon =
      'assets/word_guard/enemy_bat_typo_icon_512.webp';
  static const String enemyBatTypoFull =
      'assets/word_guard/enemy_bat_typo_full_1024.webp';

  static const String enemySlimeBlurIcon =
      'assets/word_guard/enemy_slime_blur_icon_512.webp';
  static const String enemySlimeBlurFull =
      'assets/word_guard/enemy_slime_blur_full_1024.webp';

  static const String bossTreeForgetPortrait =
      'assets/word_guard/boss_tree_forget_portrait_1024.webp';

  static const String sceneForestGate =
      'assets/word_guard/scene_forest_gate.webp';
  static const String sceneTreehouseHut =
      'assets/word_guard/scene_treehouse_hut.webp';

  static const String iconShieldCharm =
      'assets/word_guard/icon_shield_charm_512.webp';
  // ---- 魔触缺口补齐：5 区首领 / 4 机制怪 / 5 属性图标 ----
  static const String bossVineWarden =
      'assets/word_guard/boss_vine_warden.webp';
  static const String bossRainWitch = 'assets/word_guard/boss_rain_witch.webp';
  static const String bossIceWarden = 'assets/word_guard/boss_ice_warden.webp';
  static const String bossLavaKing = 'assets/word_guard/boss_lava_king.webp';
  static const String bossShadowTwin =
      'assets/word_guard/boss_shadow_twin.webp';

  static const String enemyShieldBeetle =
      'assets/word_guard/enemy_shield_beetle.webp';
  static const String enemySplitSlime =
      'assets/word_guard/enemy_split_slime.webp';
  static const String enemyHealMushroom =
      'assets/word_guard/enemy_heal_mushroom.webp';
  static const String enemySummonTotem =
      'assets/word_guard/enemy_summon_totem.webp';

  static const String iconElementWater =
      'assets/word_guard/icon_element_water.webp';
  static const String iconElementFire =
      'assets/word_guard/icon_element_fire.webp';
  static const String iconElementGrass =
      'assets/word_guard/icon_element_grass.webp';
  static const String iconElementRock =
      'assets/word_guard/icon_element_rock.webp';
  static const String iconElementThunder =
      'assets/word_guard/icon_element_thunder.webp';

  /// 宠物属性（克制环：水 → 火 → 草 → 岩 → 雷 → 水）
  static String petElementIcon(WordGuardPetId id) => switch (id) {
        WordGuardPetId.mushScout => iconElementGrass,
        WordGuardPetId.frogGuard => iconElementWater,
        WordGuardPetId.frostCat => iconElementWater,
        WordGuardPetId.flameWorm => iconElementFire,
        WordGuardPetId.windFox => iconElementThunder,
        WordGuardPetId.candyFrog => iconElementRock,
      };

  /// 区 1–5 的专属首领，区 6 沿用苔石城的苔藓巨像。
  static String bossForZone(int zoneId) => switch (zoneId) {
        1 => bossVineWarden,
        2 => bossRainWitch,
        3 => bossIceWarden,
        4 => bossLavaKing,
        5 => bossShadowTwin,
        _ => bossTreeForgetPortrait,
      };

  static const String iconWordCandy =
      'assets/word_guard/icon_word_candy_512.webp';

  // ---- 魔触 UI 套件（面板 / 按钮 / 图标 / 背景）----
  static const String uiPanelBase = 'assets/word_guard/ui_panel_base.webp';
  static const String uiPanelDialog = 'assets/word_guard/ui_panel_dialog.webp';
  static const String uiPanelDaily = 'assets/word_guard/ui_panel_daily.webp';
  static const String uiPanelStageCard =
      'assets/word_guard/ui_panel_stagecard.webp';
  static const String uiPanelShop = 'assets/word_guard/ui_panel_shop.webp';
  static const String uiPanelPetCard = 'assets/word_guard/ui_panel_petcard.webp';
  static const String uiBtnPrimary = 'assets/word_guard/ui_btn_primary.webp';
  static const String uiBtnSecondary = 'assets/word_guard/ui_btn_secondary.webp';
  static const String uiBarReward = 'assets/word_guard/ui_bar_reward.webp';
  static const String uiHudTop = 'assets/word_guard/ui_hud_top.webp';

  static const String uiIconCandy = 'assets/word_guard/ui_icon_candy.webp';
  static const String uiIconShield = 'assets/word_guard/ui_icon_shield.webp';
  static const String uiIconEggElement =
      'assets/word_guard/ui_icon_egg_element.webp';

  static const String bgHall = 'assets/word_guard/bg_hall.webp';
  static const String bgPachinko = 'assets/word_guard/bg_pachinko.webp';
  static const String bgPetRoom = 'assets/word_guard/bg_pet_room.webp';
  static const String bgMap = 'assets/word_guard/bg_map.webp';
  static const String pachinkoMachine =
      'assets/word_guard/pachinko_machine.webp';

  // ---- 整屏界面参考图（只取配色与布局，文字由代码画）----

  // ---- 奖励/成长动画 atlas（60 帧分两页打包）----
  static const String fxAtlasA = 'assets/word_guard/atlas_fx_a.webp';
  static const String fxAtlasB = 'assets/word_guard/atlas_fx_b.webp';
  static const String fxAtlasManifest = 'assets/word_guard/atlas_fx.json';


  static const List<String> all = <String>[
    petFrogGuardIcon,
    petFrogGuardPortrait,
    petFrogGuardFull,
    petMushroomScoutIcon,
    petMushroomScoutPortrait,
    petMushroomScoutFull,
    petCatFrostIcon,
    petCatFrostPortrait,
    petCatFrostFull,
    petWormFlameIcon,
    petWormFlamePortrait,
    petWormFlameFull,
    enemyBatTypoIcon,
    enemyBatTypoFull,
    enemySlimeBlurIcon,
    enemySlimeBlurFull,
    bossTreeForgetPortrait,
    bossVineWarden,
    bossRainWitch,
    bossIceWarden,
    bossLavaKing,
    bossShadowTwin,
    enemyShieldBeetle,
    enemySplitSlime,
    enemyHealMushroom,
    enemySummonTotem,
    iconElementWater,
    iconElementFire,
    iconElementGrass,
    iconElementRock,
    iconElementThunder,
    iconShieldCharm,
    iconWordCandy,
    // 魔触 UI 套件
    uiPanelBase,
    uiPanelDialog,
    uiPanelDaily,
    uiPanelStageCard,
    uiPanelShop,
    uiPanelPetCard,
    uiBtnPrimary,
    uiBtnSecondary,
    uiBarReward,
    uiHudTop,
    uiIconCandy,
    uiIconShield,
    uiIconEggElement,
    bgHall,
    bgPachinko,
    bgPetRoom,
    bgMap,
    pachinkoMachine,
    // 分区战场与怪物
    'assets/word_guard/bg_lane_zone1.webp',
    'assets/word_guard/bg_lane_zone2.webp',
    'assets/word_guard/bg_lane_zone3.webp',
    'assets/word_guard/bg_lane_zone4.webp',
    'assets/word_guard/bg_lane_zone5.webp',
    'assets/word_guard/bg_lane_zone6.webp',
    'assets/word_guard/mob_mushroom_puff.webp',
    'assets/word_guard/boss_moss_golem.webp',
    'assets/word_guard/icon_thunder_orb.webp',
  ];

  static String petIcon(WordGuardPetId id) => switch (id) {
        WordGuardPetId.frogGuard => petFrogGuardIcon,
        WordGuardPetId.mushScout => petMushroomScoutIcon,
        WordGuardPetId.frostCat => petCatFrostIcon,
        WordGuardPetId.flameWorm => petWormFlameIcon,
        WordGuardPetId.windFox => petFoxWindIcon,
        WordGuardPetId.candyFrog => petFrogCandyIcon,
      };

  static String petPortrait(WordGuardPetId id) => switch (id) {
        WordGuardPetId.frogGuard => petFrogGuardPortrait,
        WordGuardPetId.mushScout => petMushroomScoutPortrait,
        WordGuardPetId.frostCat => petCatFrostPortrait,
        WordGuardPetId.flameWorm => petWormFlamePortrait,
        WordGuardPetId.windFox => petFoxWindPortrait,
        WordGuardPetId.candyFrog => petFrogCandyPortrait,
      };

  static String petFull(WordGuardPetId id) => switch (id) {
        WordGuardPetId.frogGuard => petFrogGuardFull,
        WordGuardPetId.mushScout => petMushroomScoutFull,
        WordGuardPetId.frostCat => petCatFrostFull,
        WordGuardPetId.flameWorm => petWormFlameFull,
        WordGuardPetId.windFox => petFoxWindFull,
        WordGuardPetId.candyFrog => petFrogCandyFull,
      };
}
