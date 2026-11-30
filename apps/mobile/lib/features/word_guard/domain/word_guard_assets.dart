import 'package:flutter/material.dart';

import 'word_guard_collectibles.dart';

/// Doubao drop-in sprites shipped in the APK under `assets/img/word_guard/`.
abstract final class WordGuardAssets {
  static const String dir = 'assets/img/word_guard';

  static const String tdBg = '$dir/wg-td-bg.png';
  static const String portal = '$dir/wg-td-portal.png';
  static const String pedestal = '$dir/wg-td-pedestal.png';
  static const String mobSlime = '$dir/wg-mob-slime.png';
  static const String mobElite = '$dir/wg-mob-slime-elite.png';
  static const String uiCandy = '$dir/wg-ui-candy.png';
  static const String uiShard = '$dir/wg-ui-shard.png';
  static const String uiShield = '$dir/wg-ui-shield.png';
  static const String uiMarble = '$dir/wg-ui-marble.png';

  static const String petSparkFrog = '$dir/wg-pet-sparkFrog.png';

  static String pet(WordGuardPetId id) => switch (id) {
        WordGuardPetId.frogGuard => petSparkFrog,
        WordGuardPetId.mushScout => '$dir/wg-pet-dewMush.png',
        WordGuardPetId.frostCat => '$dir/wg-pet-leafCat.png',
        WordGuardPetId.flameWorm => '$dir/wg-pet-pebbleBug.png',
      };
}

/// Transparent PNG with emoji fallback if the asset is missing.
class WordGuardSprite extends StatelessWidget {
  const WordGuardSprite({
    super.key,
    required this.asset,
    required this.size,
    this.fallbackEmoji = '?',
  });

  final String asset;
  final double size;
  final String fallbackEmoji;

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      asset,
      width: size,
      height: size,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
      errorBuilder: (BuildContext context, Object error, StackTrace? stack) {
        return SizedBox(
          width: size,
          height: size,
          child: Center(
            child: Text(
              fallbackEmoji,
              style: TextStyle(fontSize: size * 0.55),
            ),
          ),
        );
      },
    );
  }
}
