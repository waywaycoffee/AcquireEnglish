import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../domain/word_guard_assets.dart';
import '../../domain/word_guard_collectibles.dart';
import 'wg_skin.dart';

/// 宠物动作：静止时呼吸，另有一整套可触发的动作。
enum WgPetAction { idle, play, rest, attack, hurt, win }

/// 会动的宠物形象。
///
/// 现有素材只有静态立绘，这里用受控的位移 / 缩放 / 旋转做动作层：
/// 呼吸、玩耍（连跳 + 摆头 + 星星）、休息（低头 + Zzz）、
/// 攻击（前冲后回弹）、受伤（左右抖 + 红闪）、胜利（两段跳 + 彩带）。
class WgPetActor extends StatefulWidget {
  const WgPetActor({
    required this.petId,
    this.size = 64,
    this.halo = false,
    this.action = WgPetAction.idle,
    this.actionSeq = 0,
    this.autoMood = false,
    super.key,
  });

  final WordGuardPetId petId;
  final double size;
  final bool halo;

  /// 外部触发的动作；配合 [actionSeq] 变化重放。
  final WgPetAction action;
  final int actionSeq;

  /// 大厅 / 宠物房用：自动在呼吸、玩耍、休息之间轮换。
  final bool autoMood;

  @override
  State<WgPetActor> createState() => _WgPetActorState();
}

class _WgPetActorState extends State<WgPetActor> with TickerProviderStateMixin {
  late final AnimationController _breath = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  )..repeat();

  late final AnimationController _act = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  WgPetAction _mode = WgPetAction.idle;
  Timer? _moodTimer;
  final math.Random _rng = math.Random();

  @override
  void initState() {
    super.initState();
    if (widget.autoMood) {
      _mode = WgPetAction.idle;
      _scheduleMood();
    }
    if (widget.action != WgPetAction.idle) {
      _play(widget.action);
    }
  }

  @override
  void didUpdateWidget(WgPetActor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.actionSeq != oldWidget.actionSeq &&
        widget.action != WgPetAction.idle) {
      _play(widget.action);
    }
  }

  void _scheduleMood() {
    _moodTimer?.cancel();
    _moodTimer = Timer(Duration(milliseconds: 2200 + _rng.nextInt(2400)), () {
      if (!mounted) return;
      final int roll = _rng.nextInt(10);
      if (roll < 6) {
        _play(WgPetAction.play);
      } else if (roll < 8) {
        _play(WgPetAction.rest, hold: Duration(seconds: 1 + _rng.nextInt(2)));
      } else {
        setState(() => _mode = WgPetAction.idle);
        _scheduleMood();
      }
    });
  }

  Future<void> _play(WgPetAction action, {Duration? hold}) async {
    setState(() => _mode = action);
    await _act.forward(from: 0);
    if (!mounted) return;
    if (hold != null) {
      await Future<void>.delayed(hold);
      if (!mounted) return;
    }
    if (widget.autoMood) {
      setState(() => _mode = WgPetAction.idle);
      _scheduleMood();
    } else if (action != WgPetAction.rest) {
      setState(() => _mode = WgPetAction.idle);
    }
  }

  @override
  void dispose() {
    _moodTimer?.cancel();
    _breath.dispose();
    _act.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final WordGuardPetDef def = petDef(widget.petId);
    final Widget body = Container(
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
            child: Text(
              def.emoji,
              style: TextStyle(fontSize: widget.size * 0.5),
            ),
          ),
        ),
      ),
    );

    return AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[_breath, _act]),
      builder: (BuildContext context, Widget? child) {
        final double bt = _breath.value * 2 * math.pi;
        final double at = _act.value;
        // Idle: visible bob + sway so a still portrait never looks frozen.
        double dy = math.sin(bt) * 4.8;
        double dx = math.sin(bt * 0.5) * 1.6;
        double scale = 1 + math.sin(bt) * 0.045;
        double angle = math.sin(bt * 0.7) * 0.035;
        double glow = 0;

        switch (_mode) {
          case WgPetAction.idle:
            break;
          case WgPetAction.play:
            // 两段小跳 + 左右摆头
            dy -= math.sin(at * math.pi * 2).abs() * 18;
            angle = math.sin(at * math.pi * 4) * 0.14;
            scale += 0.07 * math.sin(at * math.pi * 2).abs();
            break;
          case WgPetAction.rest:
            dy += 4;
            scale *= 0.97;
            angle = -0.07;
            break;
          case WgPetAction.attack:
            // 向前冲（-y）再回弹
            dy -= math.sin(at * math.pi) * 22;
            scale += 0.09 * math.sin(at * math.pi);
            glow = math.sin(at * math.pi);
            break;
          case WgPetAction.hurt:
            dx = math.sin(at * 42) * 6 * (1 - at);
            angle = math.sin(at * 30) * 0.06 * (1 - at);
            glow = (1 - at) * 0.6;
            break;
          case WgPetAction.win:
            dy -= math.sin(at * math.pi * 2).abs() * 26;
            scale += 0.06 * math.sin(at * math.pi * 2).abs();
            break;
        }

        Widget core = Transform.translate(
          offset: Offset(dx, dy),
          child: Transform.rotate(
            angle: angle,
            child: Transform.scale(scale: scale, child: child),
          ),
        );

        if (glow > 0) {
          final Color tint = _mode == WgPetAction.hurt
              ? WgPalette.danger
              : WgPalette.gold;
          core = Stack(
            alignment: Alignment.center,
            children: <Widget>[
              Container(
                width: widget.size * 1.30,
                height: widget.size * 1.30,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: tint.withValues(alpha: 0.22 * glow),
                ),
              ),
              core,
            ],
          );
        }

        final List<Widget> extras = <Widget>[];
        if (_mode == WgPetAction.rest) {
          extras.add(
            Positioned(
              right: -2,
              top: -10,
              child: _Bubble(
                text: 'z',
                size: 11 + 6 * (0.5 + 0.5 * math.sin(bt)),
              ),
            ),
          );
          extras.add(
            Positioned(right: 10, top: -22, child: _Bubble(text: 'z', size: 8)),
          );
        }
        if (_mode == WgPetAction.play || _mode == WgPetAction.win) {
          extras.add(
            Positioned(
              left: -4,
              top: -6,
              child: _Sparkle(progress: _act.value, color: WgPalette.gold),
            ),
          );
          extras.add(
            Positioned(
              right: -2,
              top: 4,
              child: _Sparkle(
                progress: (_act.value + 0.35) % 1,
                color: WgPalette.candy,
              ),
            ),
          );
        }
        if (extras.isEmpty) return core;
        return SizedBox(
          width: widget.size * 1.3,
          height: widget.size * 1.3,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: <Widget>[core, ...extras],
          ),
        );
      },
      child: body,
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.text, required this.size});

  final String text;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: 0.85,
      child: Text(
        text,
        style: TextStyle(
          fontSize: size,
          fontWeight: FontWeight.w900,
          color: WgPalette.leafDark,
        ),
      ),
    );
  }
}

class _Sparkle extends StatelessWidget {
  const _Sparkle({required this.progress, required this.color});

  final double progress;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final double p = progress.clamp(0.0, 1.0);
    return Opacity(
      opacity: (1 - p).clamp(0.0, 1.0),
      child: Transform.translate(
        offset: Offset(0, -14 * p),
        child: Icon(Icons.auto_awesome, size: 14, color: color),
      ),
    );
  }
}
