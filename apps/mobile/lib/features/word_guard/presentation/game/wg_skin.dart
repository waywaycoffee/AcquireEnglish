import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/theme/brand_palette.dart';
import '../../domain/word_guard_assets.dart';
import '../../domain/word_guard_collectibles.dart';

/// Word Guard 视觉层。
///
/// 口径：底色、面板、按钮一律用纯色 + 细描边 + 柔和阴影，保证文字清楚；
/// 魔触出的贴图只做背景与装饰，不再拉满铺在文字底下。
class WgPalette {
  WgPalette._();

  static const Color ink = BrandPalette.inkOnPaper;
  static const Color inkSoft = Color(0xFF5C6B5B);
  static const Color cream = Color(0xFFFFF8E7);
  static const Color paper = Color(0xFFFFFCF3);

  static const Color leaf = BrandPalette.leaf;
  static const Color leafDark = BrandPalette.leafDark;

  static const Color candy = BrandPalette.candy;
  static const Color gold = BrandPalette.gold;

  static const Color night = BrandPalette.inkBase;

  static const Color danger = BrandPalette.danger;
  static const Color dangerDeep = BrandPalette.dangerDeep;

  /// 面板描边：暖木色，低对比。
  static const Color border = Color(0x2E8A6D3C);
  static const Color line = Color(0x1F6B5A3C);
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
                Colors.black.withValues(alpha: scrim * 0.45),
                Colors.black.withValues(alpha: scrim + 0.18),
              ],
            ),
          ),
        ),
        child,
      ],
    );
  }
}

/// 干净面板：纯色底 + 细描边 + 柔和阴影。
///
/// 保留 `asset` 参数只为兼容旧调用，贴图不再铺在文字底下。
class WgPanel extends StatelessWidget {
  const WgPanel({
    required this.child,
    this.asset,
    this.padding = const EdgeInsets.fromLTRB(16, 14, 16, 16),
    this.radius = 22,
    this.tint,
    this.color,
    super.key,
  });

  final String? asset;
  final Widget child;
  final EdgeInsets padding;
  final double radius;
  final Color? tint;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final Color base = color ?? tint ?? WgPalette.paper;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: base,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: WgPalette.border, width: 1.2),
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: Color(0x24000000),
            blurRadius: 14,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}

/// 主/次按钮：纯色圆角，文字自带对比，不依赖贴图。
class WgButton extends StatelessWidget {
  const WgButton({
    required this.label,
    required this.onPressed,
    this.primary = true,
    this.height = 52,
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
    final Color bg = primary ? WgPalette.leaf : WgPalette.paper;
    final Color fg = primary ? Colors.white : WgPalette.ink;
    return Opacity(
      opacity: live ? 1 : 0.5,
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(height / 2.6),
        elevation: primary ? 2 : 0,
        shadowColor: const Color(0x44000000),
        child: InkWell(
          borderRadius: BorderRadius.circular(height / 2.6),
          onTap: live ? onPressed : null,
          child: Container(
            height: height,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(height / 2.6),
              border: Border.all(
                color: primary
                    ? WgPalette.leafDark.withValues(alpha: 0.55)
                    : WgPalette.border,
                width: 1.2,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (icon != null) ...<Widget>[
                  IconTheme(
                    data: IconThemeData(color: fg, size: 18),
                    child: icon!,
                  ),
                  const SizedBox(width: 6),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 2,
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.15,
                      fontWeight: FontWeight.w800,
                      color: fg,
                    ),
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

  /// 魔触出的插画资源：糖果球当糖果、宝箱当进化盒、宝石当碎片、盾徽当护盾。
  /// 这几张是带背景的方图，所以统一用「放大 + 圆形裁切」只取主体。
  static String artOf(WgCurrency kind) => switch (kind) {
        WgCurrency.candy => WordGuardAssets.uiBtnPrimary,
        WgCurrency.box => WordGuardAssets.uiBtnSecondary,
        WgCurrency.shard => WordGuardAssets.uiBarReward,
        WgCurrency.shield => WordGuardAssets.uiIconShield,
        WgCurrency.marble => '',
      };

  /// 插画放大倍数：`uiIconShield` 本身是干净图标，按原始比例显示。
  static double artZoomOf(WgCurrency kind) =>
      kind == WgCurrency.shield ? 1.0 : 1.85;

  static String iconOf(WgCurrency kind) => switch (kind) {
        WgCurrency.candy => WordGuardAssets.uiIconCandy,
        _ => '',
      };

  /// 没有对应插画时的兜底 emoji。
  static String emojiOf(WgCurrency kind) => switch (kind) {
        WgCurrency.candy => '🍬',
        WgCurrency.shard => '💎',
        WgCurrency.box => '🎁',
        WgCurrency.marble => '🔮',
        WgCurrency.shield => '🛡️',
      };

  static String labelOf(WgCurrency kind) => switch (kind) {
        WgCurrency.candy => '糖果',
        WgCurrency.shard => '碎片',
        WgCurrency.box => '进化盒',
        WgCurrency.marble => '弹珠',
        WgCurrency.shield => '护盾',
      };

  Widget _fallbackEmoji() => Text(
        emojiOf(kind),
        style: const TextStyle(fontSize: 14, height: 1.0),
      );

  Widget _icon() {
    final String art = artOf(kind);
    if (art.isEmpty) return _fallbackEmoji();
    final double d = 24 * artZoomOf(kind);
    return OverflowBox(
      maxWidth: d,
      maxHeight: d,
      child: Image.asset(
        art,
        width: d,
        height: d,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => _fallbackEmoji(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Container(
          height: 34,
          padding: const EdgeInsets.fromLTRB(4, 3, 10, 3),
          decoration: BoxDecoration(
            color: WgPalette.paper,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: WgPalette.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                clipBehavior: Clip.antiAlias,
                decoration: const BoxDecoration(
                  color: WgPalette.cream,
                  shape: BoxShape.circle,
                ),
                child: _icon(),
              ),
              const SizedBox(width: 5),
              Text(
                '$value',
                style: const TextStyle(
                  fontSize: 13,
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

/// 宠物头像：圆形裁切 + 描边光圈 + 默认呼吸浮动。
class WgPetAvatar extends StatefulWidget {
  const WgPetAvatar({
    required this.petId,
    this.size = 64,
    this.halo = false,
    this.animate = true,
    super.key,
  });

  final WordGuardPetId petId;
  final double size;
  final bool halo;
  final bool animate;

  @override
  State<WgPetAvatar> createState() => _WgPetAvatarState();
}

class _WgPetAvatarState extends State<WgPetAvatar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  );

  @override
  void initState() {
    super.initState();
    if (widget.animate) _c.repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final WordGuardPetDef def = petDef(widget.petId);
    final Widget core = Container(
      width: widget.size,
      height: widget.size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: WgPalette.cream,
        border: Border.all(
          color: widget.halo ? WgPalette.gold : WgPalette.border,
          width: widget.halo ? 2.4 : 1.4,
        ),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.18),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: ClipOval(
        child: Image.asset(
          WordGuardAssets.petPortrait(widget.petId),
          fit: BoxFit.cover,
          alignment: const Alignment(0, -0.12),
          errorBuilder: (_, __, ___) => Center(
            child: Text(def.emoji, style: TextStyle(fontSize: widget.size * 0.5)),
          ),
        ),
      ),
    );
    if (!widget.animate) return core;
    return AnimatedBuilder(
      animation: _c,
      builder: (BuildContext context, Widget? child) {
        final double t = _c.value * 2 * math.pi;
        return Transform.translate(
          offset: Offset(0, math.sin(t) * 2.4),
          child: Transform.scale(
            scale: 1 + math.sin(t) * 0.015,
            child: child,
          ),
        );
      },
      child: core,
    );
  }
}

/// 1–3 星评价。
class WgStars extends StatelessWidget {
  const WgStars({
    required this.count,
    this.size = 16,
    this.dark = true,
    super.key,
  });

  final int count;
  final double size;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (int i = 0; i < 3; i++)
          Icon(
            i < count ? Icons.star_rounded : Icons.star_outline_rounded,
            size: size,
            color: i < count
                ? WgPalette.gold
                : (dark ? WgPalette.line : Colors.white70),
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

/// 羊皮纸卡片，用于需要大量文字的说明。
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
        border: Border.all(color: WgPalette.border),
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
