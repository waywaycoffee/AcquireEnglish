import 'package:flutter/material.dart';

import '../../../../core/theme/brand_palette.dart';

/// 进化档位的外在表现：越进化，立绘越大、光环越强。
///
/// 素材只有一套立绘时，也要让玩家一眼看出「它长大了」，
/// 靠两件事叠出来：尺寸、外发光。
///
/// 注意：这里只用 [DecoratedBox] 包一层，不引入 Stack / Positioned，
/// 否则 Image 拿不到父级紧约束，会按原图 1024 撑开布局。
class PetStageFrame extends StatelessWidget {
  const PetStageFrame({
    required this.tier,
    required this.child,
    this.baseSize = 1.0,
    this.showHalo = true,
    super.key,
  });

  /// 1–3，对应 T1 幼年 / T2 进化 / T3 终极。
  final int tier;
  final Widget child;

  /// 调用方给的基准尺寸倍数，档位在此基础上再放大。
  final double baseSize;

  /// 是否画外发光（列表里的小图标可以关掉）。
  final bool showHalo;

  static double scaleOf(int tier) => switch (tier.clamp(1, 3)) {
        1 => 1.0,
        2 => 1.14,
        3 => 1.30,
        _ => 1.0,
      };

  @override
  Widget build(BuildContext context) {
    final int t = tier.clamp(1, 3);
    final double s = baseSize * scaleOf(t);
    if (!showHalo || t == 1) {
      return Transform.scale(scale: s, child: child);
    }
    final bool ultimate = t >= 3;
    return Transform.scale(
      scale: s,
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: BrandPalette.gold.withValues(alpha: ultimate ? 0.34 : 0.22),
              blurRadius: ultimate ? 26 : 16,
              spreadRadius: ultimate ? 5 : 2,
            ),
            if (ultimate)
              BoxShadow(
                color: BrandPalette.candy.withValues(alpha: 0.18),
                blurRadius: 40,
                spreadRadius: 8,
              ),
          ],
        ),
        child: child,
      ),
    );
  }
}
