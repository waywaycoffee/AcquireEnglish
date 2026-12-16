import 'package:flutter/material.dart';
import '../domain/growth_badge_catalog.dart';

int medalIndex(String id) => switch (id.split('_').first) {
  'streak' => 2,
  'minutes' => 4,
  'shadow' => 3,
  'video' => 1,
  'words' || 'articles' => 0,
  _ => 5,
};

class MedalArt extends StatelessWidget {
  const MedalArt(this.badge, {super.key, required this.size});
  final GrowthBadgeView badge;
  final double size;

  @override
  Widget build(BuildContext context) {
    final art = Image.asset(
      'assets/img/ae_medal_${medalIndex(badge.id)}.webp',
      width: size,
      height: size,
      fit: BoxFit.contain,
      cacheWidth: size <= 80 ? 192 : 384,
      excludeFromSemantics: true,
      errorBuilder: (_, __, ___) => Icon(badge.icon, size: size * .66),
    );
    return Semantics(
      label: badge.unlocked ? '已点亮' : '待点亮',
      child: badge.unlocked
          ? art
          : Stack(
              alignment: Alignment.center,
              children: [
                Opacity(opacity: .32, child: art),
                const CircleAvatar(
                  radius: 13,
                  backgroundColor: Color(0xFF334A59),
                  child: Icon(
                    Icons.lock_outline_rounded,
                    color: Colors.white,
                    size: 16,
                  ),
                ),
              ],
            ),
    );
  }
}
