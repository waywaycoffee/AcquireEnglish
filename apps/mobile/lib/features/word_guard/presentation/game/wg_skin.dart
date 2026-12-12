import 'package:flutter/material.dart';

import '../../../../core/theme/brand_palette.dart';
import '../../domain/word_guard_assets.dart';

/// Word Guard 视觉层：所有面板、按钮、背景都取自 `assets/word_guard/` 的
/// 魔触出图（21 张 UI + 4 张整屏 + 6 张分区战场），代码只负责排版与状态。
///
/// 取色一律转引 [BrandPalette]，与主 App 共用同一套基底与语义：
/// 底色墨、红只表危险、金橙只表奖励、绿只做场景。
class WgPalette {
  WgPalette._();

  static const Color ink = BrandPalette.inkOnPaper;
  static const Color inkSoft = Color(0xFF5C6B5B);
  static const Color cream = Color(0xFFFFF8E7);

  /// 场景色：地形与植物专用，不做界面底、不做按钮主色。
  static const Color leaf = BrandPalette.leaf;
  static const Color leafDark = BrandPalette.leafDark;

  /// 奖励语义。
  static const Color candy = BrandPalette.candy;
  static const Color gold = BrandPalette.gold;

  /// 深墨底：与主 App 同色，替换原来的纯深绿。
  static const Color night = BrandPalette.inkBase;

  /// 危险语义：掉血、Boss 攻击、答错。唯一允许用红的地方。
  static const Color danger = BrandPalette.danger;
  static const Color dangerDeep = BrandPalette.dangerDeep;
}

/// 整屏背景 + 统一暗角，保证白字可读。
class WgBackdrop extends StatelessWidget {
  const WgBackdrop({
    required this.asset,
    required this.child,
    this.scrim = 0.18,
    this.alignment = Alignment.center,
    super.key,
  });

  final String asset;
  final Widget child;
  final double scrim;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        Image.asset(
          asset,
          fit: BoxFit.cover,
          alignment: alignment,
          errorBuilder: (_, __, ___) =>
              const ColoredBox(color: WgPalette.night),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: <Color>[
                Colors.black.withValues(alpha: scrim),
                Colors.black.withValues(alpha: scrim * 0.5),
                Colors.black.withValues(alpha: scrim + 0.12),
              ],
            ),
          ),
        ),
        child,
      ],
    );
  }
}

/// 贴图面板：底图铺满，内部留一圈安全边距放内容。
class WgPanel extends StatelessWidget {
  const WgPanel({
    required this.asset,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(16, 14, 16, 16),
    this.radius = 20,
    this.tint,
    super.key,
  });

  final String asset;
  final Widget child;
  final EdgeInsets padding;
  final double radius;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Stack(
        children: <Widget>[
          Positioned.fill(
            child: Image.asset(
              asset,
              fit: BoxFit.fill,
              errorBuilder: (_, __, ___) =>
                  const ColoredBox(color: Color(0xFFFFF4DA)),
            ),
          ),
          if (tint != null)
            Positioned.fill(child: ColoredBox(color: tint!)),
          Padding(padding: padding, child: child),
        ],
      ),
    );
  }
}

/// 主/次按钮：贴图底 + 文字。
class WgButton extends StatelessWidget {
  const WgButton({
    required this.label,
    required this.onPressed,
    this.primary = true,
    this.height = 48,
    this.icon,
    this.enabled = true,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool primary;
  final double height;
  final Widget? icon;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final bool live = enabled && onPressed != null;
    return Opacity(
      opacity: live ? 1 : 0.55,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(height / 2),
          onTap: live ? onPressed : null,
          child: SizedBox(
            height: height,
            child: Stack(
              fit: StackFit.expand,
              children: <Widget>[
                Image.asset(
                  primary
                      ? WordGuardAssets.uiBtnPrimary
                      : WordGuardAssets.uiBtnSecondary,
                  fit: BoxFit.fill,
                  errorBuilder: (_, __, ___) => DecoratedBox(
                    decoration: BoxDecoration(
                      color: primary ? WgPalette.leaf : WgPalette.cream,
                      borderRadius: BorderRadius.circular(height / 2),
                    ),
                  ),
                ),
                Center(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      if (icon != null) ...<Widget>[
                        icon!,
                        const SizedBox(width: 8),
                      ],
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w900,
                          color: primary ? Colors.white : WgPalette.ink,
                          shadows: primary
                              ? const <Shadow>[
                                  Shadow(
                                    color: Color(0x66000000),
                                    offset: Offset(0, 1),
                                    blurRadius: 2,
                                  ),
                                ]
                              : null,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 资源角标：糖果 / 碎片 / 进化盒 / 弹珠 / 护盾。
enum WgCurrency { candy, shard, box, marble, shield }

class WgCurrencyChip extends StatelessWidget {
  const WgCurrencyChip({
    required this.kind,
    required this.value,
    this.onTap,
    super.key,
  });

  final WgCurrency kind;
  final int value;
  final VoidCallback? onTap;

  static String iconOf(WgCurrency kind) => switch (kind) {
        WgCurrency.candy => WordGuardAssets.uiIconCandy,
        WgCurrency.shard => WordGuardAssets.uiIconShard,
        WgCurrency.box => WordGuardAssets.uiIconBox,
        WgCurrency.marble => WordGuardAssets.uiIconMarble,
        WgCurrency.shield => WordGuardAssets.uiIconShield,
      };

  static String labelOf(WgCurrency kind) => switch (kind) {
        WgCurrency.candy => '糖果',
        WgCurrency.shard => '碎片',
        WgCurrency.box => '进化盒',
        WgCurrency.marble => '弹珠',
        WgCurrency.shield => '护盾',
      };

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Container(
          height: 34,
          padding: const EdgeInsets.fromLTRB(6, 3, 12, 3),
          decoration: BoxDecoration(
            color: const Color(0xF2FFFDF6),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0x33A98C5A)),
            boxShadow: const <BoxShadow>[
              BoxShadow(
                color: Color(0x22000000),
                blurRadius: 6,
                offset: Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Image.asset(
                iconOf(kind),
                width: 26,
                height: 26,
                errorBuilder: (_, __, ___) => const Icon(
                  Icons.circle,
                  size: 18,
                  color: WgPalette.gold,
                ),
              ),
              const SizedBox(width: 4),
              Text(
                '$value',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w900,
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

/// 1–3 星评价。
class WgStars extends StatelessWidget {
  const WgStars({required this.count, this.size = 16, super.key});

  final int count;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (int i = 0; i < 3; i++)
          Icon(
            i < count ? Icons.star_rounded : Icons.star_outline_rounded,
            size: size,
            color: i < count ? WgPalette.gold : Colors.white70,
          ),
      ],
    );
  }
}

/// 每区战场底图（6 区对应 6 张竖版森林路）。
class WgLaneArt {
  WgLaneArt._();

  static String ofZone(int zoneId) => switch (zoneId) {
        1 => 'assets/word_guard/bg_lane_zone1.webp',
        2 => 'assets/word_guard/bg_lane_zone2.webp',
        3 => 'assets/word_guard/bg_lane_zone3.webp',
        4 => 'assets/word_guard/bg_lane_zone4.webp',
        5 => 'assets/word_guard/bg_lane_zone5.webp',
        _ => 'assets/word_guard/bg_lane_zone6.webp',
      };
}

/// 半透明羊皮纸卡片，用于需要大量文字的说明。
class WgPaper extends StatelessWidget {
  const WgPaper({
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.color = const Color(0xF7FFFBF0),
    super.key,
  });

  final Widget child;
  final EdgeInsets padding;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0x339C845A)),
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: Color(0x1F000000),
            blurRadius: 10,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: child,
    );
  }
}
