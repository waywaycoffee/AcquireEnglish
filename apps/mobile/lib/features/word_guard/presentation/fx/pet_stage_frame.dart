import 'package:flutter/material.dart';

import '../../../../core/theme/brand_palette.dart';

/// 进化档位的外在表现：越进化，立绘越大、光环越强。
///
/// 素材只有一套立绘时，也要让玩家一眼看出「它长大了」，
/// 靠三件事叠出来：尺寸、光晕、底座光。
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
    final Widget art = child;

    if (!showHalo || t == 1) {
      return Transform.scale(scale: s, child: art);
    }

    final bool ultimate = t >= 3;
    return Transform.scale(
      scale: s,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: <Widget>[
          // 底座光：越进化越亮，让立绘像「站在光里」。
          Positioned(
            bottom: -6,
            child: Container(
              width: ultimate ? 96 : 76,
              height: ultimate ? 26 : 20,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                gradient: RadialGradient(
                  colors: <Color>[
                    BrandPalette.gold.withValues(alpha: ultimate ? 0.55 : 0.35),
                    BrandPalette.gold.withValues(alpha: 0),
                  ],
                ),
              ),
            ),
          ),
          // 外发光：T3 两层，T2 一层。
          if (ultimate)
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: BrandPalette.gold.withValues(alpha: 0.28),
                      blurRadius: 26,
                      spreadRadius: 6,
                    ),
                    BoxShadow(
                      color: BrandPalette.candy.withValues(alpha: 0.16),
                      blurRadius: 40,
                      spreadRadius: 10,
                    ),
                  ],
                ),
              ),
            )
          else
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: BrandPalette.gold.withValues(alpha: 0.22),
                      blurRadius: 16,
                      spreadRadius: 2,
                    ),
                  ],
                ),
              ),
            ),
          art,
        ],
      ),
    );
  }
}
