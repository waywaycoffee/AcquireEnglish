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

  static const String iconShieldCharm =
      'assets/word_guard/icon_shield_charm_512.webp';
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
  static const String uiIconMarble = 'assets/word_guard/ui_icon_marble.webp';
  static const String uiIconBox = 'assets/word_guard/ui_icon_box.webp';
  static const String uiIconShard = 'assets/word_guard/ui_icon_shard.webp';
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
  static const String screenBattle = 'assets/word_guard/screen_ui_battle.webp';
  static const String screenLoadout =
      'assets/word_guard/screen_ui_loadout.webp';
  static const String screenBoss = 'assets/word_guard/screen_ui_boss.webp';
  static const String screenResult = 'assets/word_guard/screen_ui_result.webp';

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
    uiIconMarble,
    uiIconBox,
    uiIconShard,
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
      };

  static String petPortrait(WordGuardPetId id) => switch (id) {
        WordGuardPetId.frogGuard => petFrogGuardPortrait,
        WordGuardPetId.mushScout => petMushroomScoutPortrait,
        WordGuardPetId.frostCat => petCatFrostPortrait,
        WordGuardPetId.flameWorm => petWormFlamePortrait,
      };

  static String petFull(WordGuardPetId id) => switch (id) {
        WordGuardPetId.frogGuard => petFrogGuardFull,
        WordGuardPetId.mushScout => petMushroomScoutFull,
        WordGuardPetId.frostCat => petCatFrostFull,
        WordGuardPetId.flameWorm => petWormFlameFull,
      };
}
