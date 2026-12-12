import 'package:flutter/material.dart';

import '../../../../core/theme/brand_palette.dart';

/// 进入战场的转场：黑场 → 一道品牌红光斜扫 → 战场亮起。
///
/// 设计意图（见 `design/game-replica/visual-system.md`）：主 App 是黑红体系，
/// 战场是夜森林，两者靠这层 700ms 的过渡连起来，玩家感知为「同一个 App
/// 换了个房间」，而不是切到另一个应用。
class InkRedIntro extends StatefulWidget {
  const InkRedIntro({
    required this.child,
    this.duration = const Duration(milliseconds: 720),
    this.enabled = true,
    super.key,
  });

  final Widget child;
  final Duration duration;
  final bool enabled;

  @override
  State<InkRedIntro> createState() => _InkRedIntroState();
}

class _InkRedIntroState extends State<InkRedIntro>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: widget.duration,
  );

  @override
  void initState() {
    super.initState();
    if (!widget.enabled) {
      _c.value = 1;
    } else {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        widget.child,
        AnimatedBuilder(
          animation: _c,
          builder: (BuildContext context, Widget? _) {
            final double t = _c.value;
            // 前 70% 维持全黑，末 30% 淡出，避免战场直接闪白。
            final double veil = t < 0.7 ? 1 : (1 - (t - 0.7) / 0.3);
            // 红光只在 20%–85% 之间扫过。
            final double sweepT = ((t - 0.2) / 0.65).clamp(0.0, 1.0);
            final double sweepOpacity =
                t < 0.2 || t > 0.85 ? 0 : (t < 0.35 ? (t - 0.2) / 0.15 : 1 - (t - 0.35) / 0.5);
            return IgnorePointer(
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  Opacity(
                    opacity: veil.clamp(0.0, 1.0),
                    child: const ColoredBox(color: BrandPalette.inkBase),
                  ),
                  if (sweepOpacity > 0)
                    Opacity(
                      opacity: sweepOpacity.clamp(0.0, 1.0) * 0.55,
                      child: FractionallySizedBox(
                        alignment: Alignment(-1 + sweepT * 2.2, 0),
                        widthFactor: 0.42,
                        heightFactor: 2.4,
                        child: Transform.rotate(
                          angle: 0.35,
                          child: const DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: <Color>[
                                  Color(0x00D94838),
                                  BrandPalette.brandRed,
                                  Color(0x00D94838),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}
