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
