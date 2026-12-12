import 'dart:math' as math;

import 'package:flutter/material.dart';

/// 宠物的「活着」感：不依赖逐帧素材，纯代码叠在静态立绘上的三件事。
///
/// 1. 呼吸：2.6 秒一轮的轻微缩放与上下浮动，永不完全静止；
/// 2. 偶发小动作：每 4–9 秒随机一次轻微点头（倾斜 ±2°），模拟注意力变化；
/// 3. 戳一下：挤压 → 过冲 → 回弹，带一点惯性摆动。
///
/// 真正的眨眼（只动眼睛）需要把眼睛拆成独立图层，静态立绘做不到，
/// 这一步留给后续的骨骼方案。
class PetAlive extends StatefulWidget {
  const PetAlive({
    required this.child,
    this.enabled = true,
    this.breath = 1.06,
    this.float = 3.5,
    this.reactOnTap = true,
    super.key,
  });

  final Widget child;
  final bool enabled;

  /// 呼吸时的最大放大倍数。
  final double breath;

  /// 上下浮动幅度（逻辑像素）。
  final double float;

  /// 点击时是否播放回弹。
  final bool reactOnTap;

  @override
  State<PetAlive> createState() => _PetAliveState();
}

class _PetAliveState extends State<PetAlive> with TickerProviderStateMixin {
  late final AnimationController _breath = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );
  late final AnimationController _tap = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 460),
  );
  late final AnimationController _nod = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  final math.Random _rnd = math.Random();
  bool _disposed = false;

  @override
  void initState() {
    super.initState();
    if (widget.enabled) {
      _breath.repeat(reverse: true);
      _scheduleNod();
    }
  }

  void _scheduleNod() {
    if (_disposed || !widget.enabled) return;
    final int wait = 2200 + _rnd.nextInt(2800);
    Future<void>.delayed(Duration(milliseconds: wait)).then((_) {
      if (_disposed || !mounted || !widget.enabled) return;
      _nod.forward(from: 0).whenComplete(() {
        if (!_disposed && mounted) _scheduleNod();
      });
    });
  }

  void _onTap() {
    if (!widget.enabled || !widget.reactOnTap || _disposed) return;
    _tap.forward(from: 0);
  }

  @override
  void dispose() {
    _disposed = true;
    _breath.dispose();
    _tap.dispose();
    _nod.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _onTap,
      child: AnimatedBuilder(
        animation: Listenable.merge(<Listenable>[_breath, _tap, _nod]),
        builder: (BuildContext context, Widget? child) {
          final double b = Curves.easeInOut.transform(_breath.value);
          final double breathScale = 1 + (widget.breath - 1) * b;
          final double dy = -widget.float * b;

          // 点头：0→1 的一次正向倾斜再回正，带一点回弹。
          final double n = Curves.easeInOut.transform(_nod.value);
          final double nodAngle = n == 0
              ? 0
              : math.sin(n * math.pi) * 0.06 * math.pi;

          // 戳一下：前 40% 挤压，随后过冲，末段回弹。
          double sx = 1;
          double sy = 1;
          if (_tap.isAnimating) {
            final double t = _tap.value;
            if (t < 0.4) {
              final double k = t / 0.4;
              sx = 1 + 0.07 * k;
              sy = 1 - 0.07 * k;
            } else {
              final double k = (t - 0.4) / 0.6;
              final double wobble = math.sin(k * math.pi * 2) * (1 - k);
              sx = 1 - 0.05 * wobble;
              sy = 1 + 0.05 * wobble;
            }
          }

          return Transform.translate(
            offset: Offset(0, dy),
            child: Transform.rotate(
              angle: nodAngle,
              child: Transform(
                alignment: Alignment.bottomCenter,
                transform: Matrix4.diagonal3Values(
                  sx * breathScale,
                  sy * breathScale,
                  1,
                ),
                child: child,
              ),
            ),
          );
        },
        child: widget.child,
      ),
    );
  }
}
