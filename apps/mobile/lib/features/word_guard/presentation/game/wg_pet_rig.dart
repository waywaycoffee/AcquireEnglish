import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../../domain/word_guard_collectibles.dart';
import 'wg_skin.dart';

/// 宠物动作。
///
/// [idle] 呼吸 / [walk] 走路循环 / [play] 起跳 / [rest] 打盹 /
/// [attack] 扑击 / [hurt] 受击 / [win] 胜利 / [evolve] 进化。
enum WgPetAction {
  idle,
  walk,
  play,
  eat,
  love,
  rest,
  attack,
  hurt,
  win,
  evolve,
  read,
  listen,
  collect,
  highFive,
  cheer,
  wave,
  speak,
  write,
  think,
  trophy,
}

/// 宠物的可动部件。
///
/// 之前宠物只有一张静态立绘，动作靠整图位移 / 缩放做，看着像"贴纸在晃"。
/// 这里把立绘切成部件（耳、尾、手、脚、眼、头顶火焰……），每个部件绕自己的
/// 关节做旋转 / 位移 / 变形，再由状态机按时间轴驱动，得到连续的卡通动作。
enum WgPetPartId {
  crest,
  earL,
  earR,
  tail,
  pawL,
  pawR,
  armL,
  armR,
  footL,
  footR,
  eyeL,
  eyeR,
  mouth,
  bell,
}

/// 一个部件：从立绘上裁一块区域，绕 [joint] 摆动。
class WgPetPart {
  const WgPetPart(
    this.id,
    this.rect,
    this.joint, {
    this.oval = true,
    this.z = 1,
  });

  final WgPetPartId id;

  /// 裁切范围（相对整图 0–1）。
  final Rect rect;

  /// 关节位置（相对整图 0–1），旋转 / 缩放绕它发生。
  final Offset joint;

  /// true 用椭圆裁切（圆润部件），false 用矩形。
  final bool oval;

  /// 绘制层次：0 最底，数字越大越靠上。
  final int z;
}

/// 一只宠物的骨架定义。
class WgPetRig {
  const WgPetRig({
    required this.parts,
    this.fit = 1.0,
    this.bodyPivot = const Offset(0.5, 0.92),
    this.lidColor = const Color(0xFFEBA05E),
    this.lidLineColor = const Color(0xFF5A3A22),
    this.blinkParts = const <WgPetPartId>[WgPetPartId.eyeL, WgPetPartId.eyeR],
  });

  final List<WgPetPart> parts;

  /// 相对基准尺寸的缩放：各张立绘留白不一样，用它把体型统一到同一视觉大小。
  final double fit;

  /// 身体缩放 / 旋转的锚点，默认在脚底中心（落地压扁才自然）。
  final Offset bodyPivot;

  /// 眨眼时盖下来的眼睑色（取宠物额头色）。
  final Color lidColor;

  /// 闭眼那条线。
  final Color lidLineColor;

  /// 需要参与眨眼的部件。
  final List<WgPetPartId> blinkParts;

  List<WgPetPart> get sortedParts {
    final List<WgPetPart> list = List<WgPetPart>.of(parts);
    list.sort((WgPetPart a, WgPetPart b) => a.z.compareTo(b.z));
    return list;
  }

  WgPetPart? part(WgPetPartId id) {
    for (final WgPetPart p in parts) {
      if (p.id == id) return p;
    }
    return null;
  }
}

/// 单个部件当帧的姿态。
class WgPartXf {
  const WgPartXf({
    this.rot = 0,
    this.dx = 0,
    this.dy = 0,
    this.sx = 1,
    this.sy = 1,
  });

  final double rot;

  /// 位移，单位是整图边长的比例（0.01 = 1%）。
  final double dx;
  final double dy;
  final double sx;
  final double sy;

  static const WgPartXf none = WgPartXf();
}

/// 整只宠物当帧的姿态。
class WgPetPose {
  WgPetPose({
    this.bodyDx = 0,
    this.bodyDy = 0,
    this.bodyRot = 0,
    this.bodySx = 1,
    this.bodySy = 1,
    this.eyeOpen = 1,
    this.glow = 0,
    this.flameFlicker = 0,
    Map<WgPetPartId, WgPartXf>? parts,
  }) : parts = parts ?? <WgPetPartId, WgPartXf>{};

  final double bodyDx;
  final double bodyDy;
  final double bodyRot;
  final double bodySx;
  final double bodySy;

  /// 1 睁眼，0 闭眼。
  final double eyeOpen;
  final double glow;

  /// 火焰 / 光效抖动，0–1。
  final double flameFlicker;

  final Map<WgPetPartId, WgPartXf> parts;

  WgPartXf xf(WgPetPartId id) => parts[id] ?? WgPartXf.none;
}

double _smooth(double p) {
  final double t = p.clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

double _easeOutElastic(double p) {
  final double t = p.clamp(0.0, 1.0);
  if (t == 0 || t == 1) return t;
  const double c = (2 * math.pi) / 3;
  return math.pow(2, -10 * t) * math.sin((t * 10 - 0.75) * c) + 1;
}

double _seg(double p, double a, double b) =>
    ((p - a) / (b - a)).clamp(0.0, 1.0);

/// 把动作 + 时间解算成姿态。
///
/// 所有动作都是时间的连续函数（或用缓动曲线插值的分段），
/// 因此每一帧都不重复、不会像固定帧循环那样"卡点"。
WgPetPose solvePetPose({
  required WgPetAction action,
  required double seconds,
  required double phase,
  required double blink,
  required WgPetRig rig,
  double power = 1,
}) {
  final Map<WgPetPartId, WgPartXf> parts = <WgPetPartId, WgPartXf>{};
  double bodyDx = 0;
  double bodyDy = 0;
  double bodyRot = 0;
  double bodySx = 1;
  double bodySy = 1;
  double glow = 0;

  final double sw = math.sin(phase * 2 * math.pi);
  final bool hasFlame = rig.part(WgPetPartId.crest) != null;

  switch (action) {
    case WgPetAction.write:
    case WgPetAction.think:
    case WgPetAction.trophy:
      final double lift = math.sin(math.pi * phase);
      final double beat = math.sin(phase * 8 * math.pi) * lift;
      final bool writing = action == WgPetAction.write;
      final bool trophy = action == WgPetAction.trophy;
      bodyRot = writing
          ? .06 * lift + .025 * beat
          : trophy
          ? .04 * beat
          : -.18 * lift;
      bodyDy = trophy
          ? -.085 * lift
          : writing
          ? .04 * lift
          : .015 * beat;
      bodySy = 1 + .025 * beat;
      glow = trophy ? lift : 0;
      _addXf(parts, WgPetPartId.tail, WgPartXf(rot: .24 * beat));
      _addXf(parts, WgPetPartId.earR, WgPartXf(rot: .22 * lift));
      for (final WgPetPartId id in <WgPetPartId>[
        WgPetPartId.pawR,
        WgPetPartId.armR,
      ]) {
        _addXf(
          parts,
          id,
          WgPartXf(
            rot: writing ? -.25 * beat : -.64 * lift,
            dy: writing ? .026 * beat : -.09 * lift,
          ),
        );
      }
      for (final WgPetPartId id in <WgPetPartId>[
        WgPetPartId.pawL,
        WgPetPartId.armL,
      ]) {
        _addXf(
          parts,
          id,
          WgPartXf(
            rot: trophy ? .64 * lift : .15 * lift,
            dy: trophy ? -.09 * lift : 0,
          ),
        );
      }
    case WgPetAction.wave:
    case WgPetAction.read:
    case WgPetAction.listen:
    case WgPetAction.collect:
    case WgPetAction.highFive:
    case WgPetAction.cheer:
    case WgPetAction.speak:
      final double envelope = math.sin(math.pi * phase);
      final double beat = math.sin(phase * math.pi * 4) * envelope;
      final bool reading = action == WgPetAction.read;
      final bool hearing = action == WgPetAction.listen;
      final bool clap = action == WgPetAction.highFive;
      final bool wave = action == WgPetAction.wave;
      final bool speaking = action == WgPetAction.speak;
      final bool collecting = action == WgPetAction.collect;
      final double reach = clap ? math.pow(envelope, 4).toDouble() : envelope;
      bodyRot = hearing
          ? -.15 * reach
          : reading
          ? .045 * beat
          : .055 * beat;
      bodyDy = reading
          ? .02 * reach
          : clap
          ? -.055 * reach
          : -.012 * beat;
      bodySy = 1 + (hearing ? .035 * reach : .022 * beat);
      _addXf(
        parts,
        WgPetPartId.earL,
        WgPartXf(rot: hearing ? -.39 * reach : -.10 * beat),
      );
      _addXf(
        parts,
        WgPetPartId.earR,
        WgPartXf(rot: hearing ? .12 * beat : .10 * beat),
      );
      _addXf(parts, WgPetPartId.tail, WgPartXf(rot: .28 * beat));
      _addXf(
        parts,
        WgPetPartId.mouth,
        WgPartXf(dy: speaking ? .024 * beat : 0),
      );
      for (final id in [WgPetPartId.pawR, WgPetPartId.armR]) {
        _addXf(
          parts,
          id,
          WgPartXf(
            rot: wave
                ? -.58 * reach + .33 * beat
                : clap
                ? -.72 * reach
                : -.16 * beat,
            dy: clap || wave
                ? -.09 * reach
                : collecting
                ? -.06 * reach
                : -.02 * beat,
          ),
        );
      }
      for (final id in [WgPetPartId.pawL, WgPetPartId.armL]) {
        _addXf(
          parts,
          id,
          WgPartXf(
            rot: collecting ? .42 * reach : .14 * beat,
            dy: collecting ? -.06 * reach : .02 * beat,
          ),
        );
      }
      glow = clap || collecting ? .65 * reach : 0;
    case WgPetAction.idle:
      // 呼吸：横向压、纵向拉，脚底锚点不动
      bodySy = 1 + 0.028 * sw;
      bodySx = 1 - 0.020 * sw;
      bodyDy = -0.007 * sw;
      bodyRot = 0.012 * math.sin(seconds * 1.15);
      _addXf(
        parts,
        WgPetPartId.earL,
        WgPartXf(rot: 0.062 * math.sin(seconds * 2.6) + 0.02),
      );
      _addXf(
        parts,
        WgPetPartId.earR,
        WgPartXf(rot: -0.062 * math.sin(seconds * 2.6 + 0.55) - 0.02),
      );
      _addXf(
        parts,
        WgPetPartId.tail,
        WgPartXf(rot: 0.20 * math.sin(seconds * 1.9)),
      );
      _addXf(
        parts,
        WgPetPartId.pawL,
        WgPartXf(dy: 0.004 * math.sin(seconds * 2.2 + 0.6)),
      );
      _addXf(
        parts,
        WgPetPartId.pawR,
        WgPartXf(dy: 0.004 * math.sin(seconds * 2.2 + 1.5)),
      );
      _addXf(
        parts,
        WgPetPartId.armL,
        WgPartXf(rot: 0.06 * math.sin(seconds * 2.0 + 0.9)),
      );
      _addXf(
        parts,
        WgPetPartId.armR,
        WgPartXf(rot: -0.06 * math.sin(seconds * 2.0 + 0.3)),
      );
      if (hasFlame) {
        _addXf(
          parts,
          WgPetPartId.crest,
          WgPartXf(rot: 0.05 * math.sin(seconds * 3.1), sy: 1 + 0.05 * sw),
        );
      }
      if (rig.part(WgPetPartId.bell) != null) {
        _addXf(
          parts,
          WgPetPartId.bell,
          WgPartXf(rot: 0.10 * math.sin(seconds * 2.4)),
        );
      }
      break;

    case WgPetAction.walk:
      final double ph = phase * 2 * math.pi;
      final double step = math.sin(ph);
      bodyDy = -0.009 * step.abs();
      bodyRot = 0.030 * step;
      bodySy = 1 + 0.018 * step.abs();
      bodySx = 1 - 0.012 * step.abs();
      _addXf(parts, WgPetPartId.earL, WgPartXf(rot: -0.10 * step));
      _addXf(
        parts,
        WgPetPartId.earR,
        WgPartXf(rot: -0.08 * step, dy: 0.004 * step),
      );
      _addXf(parts, WgPetPartId.tail, WgPartXf(rot: 0.26 * math.sin(ph + 0.7)));
      _addXf(
        parts,
        WgPetPartId.footL,
        WgPartXf(
          dy: -0.014 * math.max(0, math.sin(ph)),
          rot: 0.16 * math.max(0, math.sin(ph)),
        ),
      );
      _addXf(
        parts,
        WgPetPartId.footR,
        WgPartXf(
          dy: -0.014 * math.max(0, math.sin(ph + math.pi)),
          rot: -0.16 * math.max(0, math.sin(ph + math.pi)),
        ),
      );
      _addXf(parts, WgPetPartId.armL, WgPartXf(rot: 0.18 * math.sin(ph + 0.4)));
      _addXf(
        parts,
        WgPetPartId.armR,
        WgPartXf(rot: -0.18 * math.sin(ph + 0.4)),
      );
      break;

    case WgPetAction.eat:
      final double chew = math.sin(phase * math.pi * 10);
      bodySy = 1 + .035 * chew;
      bodyDy = .012 * chew;
      for (final WgPetPartId part in [WgPetPartId.pawL, WgPetPartId.pawR]) {
        _addXf(parts, part, WgPartXf(dy: -.05 + .012 * chew));
      }
      break;
    case WgPetAction.love:
      final double sway = math.sin(phase * math.pi * 4);
      bodyRot = .12 * sway;
      bodyDy = -.024 * sway.abs();
      _addXf(parts, WgPetPartId.tail, WgPartXf(rot: .35 * sway));
      _addXf(parts, WgPetPartId.earL, WgPartXf(rot: .18 * sway));
      _addXf(parts, WgPetPartId.earR, WgPartXf(rot: -.18 * sway));
      break;
    case WgPetAction.play:
      // 蓄力 → 起跳 → 落地压扁 → 弹性回位，1.15s
      final double p = phase;
      if (p < 0.16) {
        final double k = _smooth(p / 0.16);
        bodySy = 1 - 0.14 * k;
        bodySx = 1 + 0.11 * k;
        bodyDy = 0.010 * k;
        _addXf(parts, WgPetPartId.earL, WgPartXf(rot: 0.16 * k));
        _addXf(parts, WgPetPartId.earR, WgPartXf(rot: -0.16 * k));
        _addXf(parts, WgPetPartId.tail, WgPartXf(rot: -0.22 * k));
      } else if (p < 0.60) {
        final double k = _seg(p, 0.16, 0.60);
        final double lift = math.sin(k * math.pi);
        bodyDy = -0.055 * lift;
        bodySy = 1 + 0.10 * lift;
        bodySx = 1 - 0.07 * lift;
        bodyRot = 0.06 * math.sin(k * math.pi * 2);
        _addXf(
          parts,
          WgPetPartId.earL,
          WgPartXf(rot: 0.24 * lift, dy: 0.010 * lift),
        );
        _addXf(
          parts,
          WgPetPartId.earR,
          WgPartXf(rot: -0.20 * lift, dy: 0.008 * lift),
        );
        _addXf(
          parts,
          WgPetPartId.tail,
          WgPartXf(rot: 0.34 * math.sin(k * math.pi * 2)),
        );
        _addXf(parts, WgPetPartId.armL, WgPartXf(dy: -0.020 * lift));
        _addXf(parts, WgPetPartId.armR, WgPartXf(dy: -0.020 * lift));
        _addXf(parts, WgPetPartId.footL, WgPartXf(dy: 0.012 * lift));
        _addXf(parts, WgPetPartId.footR, WgPartXf(dy: 0.012 * lift));
        if (hasFlame) {
          _addXf(
            parts,
            WgPetPartId.crest,
            WgPartXf(sy: 1 + 0.18 * lift, rot: 0.06 * lift),
          );
        }
      } else {
        final double k = _easeOutElastic(_seg(p, 0.60, 1.0));
        final double squash = (1 - k) * 0.16;
        bodySy = 1 - squash;
        bodySx = 1 + squash * 0.9;
        bodyDy = 0.008 * (1 - k);
        _addXf(parts, WgPetPartId.earL, WgPartXf(rot: -0.18 * (1 - k)));
        _addXf(parts, WgPetPartId.earR, WgPartXf(rot: 0.18 * (1 - k)));
        _addXf(parts, WgPetPartId.tail, WgPartXf(rot: -0.16 * (1 - k)));
      }
      break;

    case WgPetAction.rest:
      bodySy = 1 + 0.014 * sw * 0.6;
      bodySx = 1 - 0.010 * sw * 0.6;
      bodyDy = 0.012;
      bodyRot = -0.03;
      _addXf(parts, WgPetPartId.earL, const WgPartXf(rot: 0.22));
      _addXf(parts, WgPetPartId.earR, const WgPartXf(rot: -0.20));
      _addXf(
        parts,
        WgPetPartId.tail,
        WgPartXf(rot: 0.10 * math.sin(seconds * 0.9)),
      );
      _addXf(parts, WgPetPartId.armL, const WgPartXf(rot: 0.10, dy: 0.010));
      _addXf(parts, WgPetPartId.armR, const WgPartXf(rot: -0.10, dy: 0.010));
      if (hasFlame) {
        _addXf(
          parts,
          WgPetPartId.crest,
          WgPartXf(sy: 0.88, rot: 0.08 * math.sin(seconds * 1.4)),
        );
      }
      break;

    case WgPetAction.attack:
      // 后仰蓄力 → 前扑 → 回弹，0.62s
      final double p = phase;
      if (p < 0.30) {
        final double k = _smooth(p / 0.30);
        bodyRot = -0.10 * k;
        bodyDy = 0.012 * k;
        bodySx = 1 + 0.06 * k;
        bodySy = 1 - 0.05 * k;
        _addXf(parts, WgPetPartId.earL, WgPartXf(rot: 0.26 * k));
        _addXf(parts, WgPetPartId.earR, WgPartXf(rot: -0.26 * k));
        _addXf(parts, WgPetPartId.tail, WgPartXf(rot: -0.30 * k));
        if (hasFlame) {
          _addXf(parts, WgPetPartId.crest, WgPartXf(sy: 1 + 0.22 * k));
        }
        glow = 0.35 * k;
      } else if (p < 0.55) {
        final double k = _smooth(_seg(p, 0.30, 0.55));
        bodyRot = -0.10 + 0.22 * k;
        bodyDy = 0.012 - 0.055 * k;
        bodySx = 1 + 0.06 - 0.16 * k;
        bodySy = 1 - 0.05 + 0.12 * k;
        _addXf(
          parts,
          WgPetPartId.earL,
          WgPartXf(rot: 0.26 - 0.5 * k, dy: -0.01 * k),
        );
        _addXf(
          parts,
          WgPetPartId.earR,
          WgPartXf(rot: -0.26 + 0.5 * k, dy: -0.01 * k),
        );
        _addXf(parts, WgPetPartId.tail, WgPartXf(rot: -0.30 + 0.6 * k));
        _addXf(parts, WgPetPartId.armL, WgPartXf(rot: -0.4 * k, dy: -0.02 * k));
        _addXf(parts, WgPetPartId.armR, WgPartXf(rot: 0.4 * k, dy: -0.02 * k));
        if (hasFlame) {
          _addXf(
            parts,
            WgPetPartId.crest,
            WgPartXf(sy: 1 + 0.22 - 0.4 * k, rot: 0.2 * k),
          );
        }
        glow = 0.35 + 0.65 * k;
      } else {
        final double k = _easeOutElastic(_seg(p, 0.55, 1.0));
        bodyRot = 0.12 * (1 - k);
        bodyDy = -0.043 * (1 - k);
        bodySx = 0.90 + 0.10 * k;
        bodySy = 1.07 - 0.07 * k;
        _addXf(parts, WgPetPartId.earL, WgPartXf(rot: -0.24 * (1 - k)));
        _addXf(parts, WgPetPartId.earR, WgPartXf(rot: 0.24 * (1 - k)));
        glow = 1 - k;
      }
      break;

    case WgPetAction.hurt:
      // 一记闷击：先压扁，再带阻尼左右抖
      final double p = phase;
      final double damp = math.exp(-6 * p);
      final double shake = math.sin(p * 46) * 0.030 * damp;
      bodyDx = shake;
      bodyRot = shake * 1.2;
      bodySy = 1 - 0.13 * math.exp(-9 * p);
      bodySx = 1 + 0.12 * math.exp(-9 * p);
      _addXf(parts, WgPetPartId.earL, WgPartXf(rot: 0.5 * math.exp(-7 * p)));
      _addXf(parts, WgPetPartId.earR, WgPartXf(rot: -0.5 * math.exp(-7 * p)));
      _addXf(parts, WgPetPartId.tail, WgPartXf(rot: -0.4 * math.exp(-6 * p)));
      glow = 0.8 * math.exp(-5 * p);
      break;

    case WgPetAction.win:
      // 两连跳 + 举手 + 撒花
      final double p = phase;
      final double hop = math.max(
        math.sin(_seg(p, 0.0, 0.5) * math.pi),
        math.sin(_seg(p, 0.5, 1.0) * math.pi),
      );
      bodyDy = -0.058 * hop;
      bodySy = 1 + 0.09 * hop;
      bodySx = 1 - 0.06 * hop;
      bodyRot = 0.05 * math.sin(p * math.pi * 4);
      _addXf(
        parts,
        WgPetPartId.armL,
        WgPartXf(rot: -0.55 * hop, dy: -0.030 * hop),
      );
      _addXf(
        parts,
        WgPetPartId.armR,
        WgPartXf(rot: 0.55 * hop, dy: -0.030 * hop),
      );
      _addXf(parts, WgPetPartId.earL, WgPartXf(rot: 0.28 * hop));
      _addXf(parts, WgPetPartId.earR, WgPartXf(rot: -0.28 * hop));
      _addXf(
        parts,
        WgPetPartId.tail,
        WgPartXf(rot: 0.42 * math.sin(p * math.pi * 3)),
      );
      glow = hop;
      break;

    case WgPetAction.evolve:
      // 进化：光束上冲 + 全身律动
      final double p = phase;
      final double k = _seg(p, 0.0, 0.25);
      final double pulse = math.sin(_seg(p, 0.25, 1.0) * math.pi * 3);
      bodySy = 1 + 0.06 * k + 0.03 * pulse;
      bodySx = 1 - 0.04 * k;
      bodyDy = -0.010 * k;
      _addXf(parts, WgPetPartId.earL, WgPartXf(rot: 0.3 * k));
      _addXf(parts, WgPetPartId.earR, WgPartXf(rot: -0.3 * k));
      _addXf(
        parts,
        WgPetPartId.tail,
        WgPartXf(rot: 0.5 * math.sin(p * math.pi * 3)),
      );
      if (hasFlame) {
        _addXf(
          parts,
          WgPetPartId.crest,
          WgPartXf(sy: 1 + 0.3 * k, rot: 0.08 * pulse),
        );
      }
      glow = (0.4 + 0.6 * pulse).clamp(0.0, 1.0);
      break;
  }

  if (power != 1 && action == WgPetAction.attack) {
    bodySx = 1 + (bodySx - 1) * power;
    bodySy = 1 + (bodySy - 1) * power;
    bodyDy = bodyDy * power;
  }

  return WgPetPose(
    bodyDx: bodyDx,
    bodyDy: bodyDy,
    bodyRot: bodyRot,
    bodySx: bodySx,
    bodySy: bodySy,
    eyeOpen: blink,
    glow: glow.clamp(0.0, 1.0),
    flameFlicker: (0.5 + 0.5 * math.sin(seconds * 6.2)).clamp(0.0, 1.0),
    parts: parts,
  );
}

void _addXf(Map<WgPetPartId, WgPartXf> map, WgPetPartId id, WgPartXf xf) {
  final WgPartXf prev = map[id] ?? WgPartXf.none;
  map[id] = WgPartXf(
    rot: prev.rot + xf.rot,
    dx: prev.dx + xf.dx,
    dy: prev.dy + xf.dy,
    sx: prev.sx * xf.sx,
    sy: prev.sy * xf.sy,
  );
}

/// 把姿态画出来：主体一次，部件逐个叠加。
class WgPetPainter extends CustomPainter {
  WgPetPainter({
    required this.image,
    required this.rig,
    required this.pose,
    this.zoom = 1.10,
  });

  final ui.Image image;
  final WgPetRig rig;
  final WgPetPose pose;
  final double zoom;

  @override
  void paint(Canvas canvas, Size size) {
    final double s = size.shortestSide * zoom * rig.fit;
    final double ox = (size.width - s) / 2;
    final double oy = (size.height - s) / 2;
    final Paint paint = Paint()..filterQuality = FilterQuality.medium;

    Offset px(Offset n) => Offset(ox + n.dx * s, oy + n.dy * s);
    Rect pxRect(Rect r) => Rect.fromLTWH(
      ox + r.left * s,
      oy + r.top * s,
      r.width * s,
      r.height * s,
    );

    canvas.save();
    final Offset bp = px(rig.bodyPivot);
    canvas.translate(bp.dx + pose.bodyDx * s, bp.dy + pose.bodyDy * s);
    canvas.rotate(pose.bodyRot);
    canvas.scale(pose.bodySx, pose.bodySy);
    canvas.translate(-bp.dx, -bp.dy);

    // 主体：整张立绘打底，部件在它之上做局部动作
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      Rect.fromLTWH(ox, oy, s, s),
      paint,
    );

    for (final WgPetPart part in rig.sortedParts) {
      final WgPartXf xf = pose.xf(part.id);
      final bool blinkPart = rig.blinkParts.contains(part.id);
      final double lid = blinkPart ? (1 - pose.eyeOpen).clamp(0.0, 1.0) : 0.0;

      canvas.save();
      final Offset jp = px(part.joint);
      canvas.translate(jp.dx + xf.dx * s, jp.dy + xf.dy * s);
      canvas.rotate(xf.rot);
      canvas.scale(xf.sx, xf.sy);
      canvas.translate(-jp.dx, -jp.dy);

      final Rect dst = pxRect(part.rect);
      // 部件略微外扩，压住边缘接缝
      final Rect src = Rect.fromLTWH(
        (part.rect.left - 0.004).clamp(0.0, 1.0) * image.width,
        (part.rect.top - 0.004).clamp(0.0, 1.0) * image.height,
        (part.rect.width + 0.008) * image.width,
        (part.rect.height + 0.008) * image.height,
      );

      if (part.oval) {
        canvas.save();
        canvas.clipPath(Path()..addOval(dst.inflate(dst.width * 0.02)));
        canvas.drawImageRect(image, src, dst.inflate(dst.width * 0.02), paint);
        canvas.restore();
      } else {
        canvas.drawImageRect(image, src, dst, paint);
      }

      if (lid > 0.02) {
        // 眼睑从眼睛上沿压下来，颜色取额头色；用椭圆裁切，边缘不留方角
        final Rect eye = dst;
        final double h = eye.height * lid;
        canvas.save();
        canvas.clipPath(Path()..addOval(eye.inflate(eye.width * 0.02)));
        final Paint lidPaint = Paint()..color = rig.lidColor;
        canvas.drawRect(
          Rect.fromLTWH(
            eye.left,
            eye.top - eye.height * 0.06,
            eye.width,
            h + eye.height * 0.06,
          ),
          lidPaint,
        );
        final Paint linePaint = Paint()
          ..color = rig.lidLineColor.withValues(alpha: 0.85)
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.4, eye.height * 0.10)
          ..strokeCap = StrokeCap.round;
        final Path arc = Path()
          ..moveTo(eye.left + eye.width * 0.14, eye.top + h)
          ..quadraticBezierTo(
            eye.center.dx,
            eye.top + h + eye.height * 0.12,
            eye.right - eye.width * 0.14,
            eye.top + h,
          );
        canvas.drawPath(arc, linePaint);
        canvas.restore();
      }

      canvas.restore();
    }

    canvas.restore();

    if (pose.glow > 0.01) {
      final Paint glowPaint = Paint()
        ..shader = ui.Gradient.radial(
          Offset(size.width / 2, size.height * 0.55),
          size.shortestSide * 0.62,
          <Color>[
            WgPalette.gold.withValues(alpha: 0.34 * pose.glow),
            WgPalette.gold.withValues(alpha: 0.0),
          ],
        );
      canvas.drawRect(Offset.zero & size, glowPaint);
    }
  }

  @override
  bool shouldRepaint(WgPetPainter old) =>
      old.pose != pose || old.image != image || old.zoom != zoom;
}

/// 立绘解码缓存：每个资源只解一次，后续绘制直接复用 [ui.Image]。
class WgPetImageCache {
  WgPetImageCache._();

  static final Map<String, ui.Image> _cache = <String, ui.Image>{};
  static final Map<String, Future<ui.Image?>> _pending =
      <String, Future<ui.Image?>>{};

  static ui.Image? get(String asset) => _cache[asset];

  static Future<ui.Image?> load(String asset) {
    final ui.Image? hit = _cache[asset];
    if (hit != null) return Future<ui.Image?>.value(hit);
    return _pending.putIfAbsent(asset, () async {
      try {
        final ByteData data = await rootBundle.load(asset);
        final ui.Codec codec = await ui.instantiateImageCodec(
          data.buffer.asUint8List(),
        );
        final ui.FrameInfo frame = await codec.getNextFrame();
        _cache[asset] = frame.image;
        return frame.image;
      } catch (_) {
        _pending.remove(asset);
        return null;
      }
    });
  }
}

/// 每只宠物的骨架：部件位置按 1024 立绘标定。
WgPetRig petRigFor(WordGuardPetId id) {
  switch (id) {
    case WordGuardPetId.hamster:
      return const WgPetRig(
        fit: 1.06,
        lidColor: Color(0xFFEBA05E),
        lidLineColor: Color(0xFF6B3F1E),
        parts: <WgPetPart>[
          WgPetPart(
            WgPetPartId.tail,
            Rect.fromLTRB(0.095, 0.595, 0.280, 0.835),
            Offset(0.250, 0.690),
          ),
          WgPetPart(
            WgPetPartId.earL,
            Rect.fromLTRB(0.245, 0.055, 0.398, 0.238),
            Offset(0.322, 0.220),
            z: 2,
          ),
          WgPetPart(
            WgPetPartId.earR,
            Rect.fromLTRB(0.608, 0.040, 0.798, 0.228),
            Offset(0.702, 0.208),
            z: 2,
          ),
          WgPetPart(
            WgPetPartId.footL,
            Rect.fromLTRB(0.265, 0.840, 0.405, 0.945),
            Offset(0.335, 0.872),
            z: 2,
          ),
          WgPetPart(
            WgPetPartId.footR,
            Rect.fromLTRB(0.685, 0.840, 0.825, 0.945),
            Offset(0.755, 0.872),
            z: 2,
          ),
          WgPetPart(
            WgPetPartId.pawL,
            Rect.fromLTRB(0.440, 0.475, 0.705, 0.665),
            Offset(0.572, 0.645),
            z: 3,
          ),
          WgPetPart(
            WgPetPartId.eyeL,
            Rect.fromLTRB(0.382, 0.200, 0.512, 0.342),
            Offset(0.447, 0.272),
            z: 4,
          ),
          WgPetPart(
            WgPetPartId.eyeR,
            Rect.fromLTRB(0.578, 0.196, 0.708, 0.338),
            Offset(0.643, 0.268),
            z: 4,
          ),
        ],
      );

    case WordGuardPetId.catSnow:
      return const WgPetRig(
        fit: 1.02,
        lidColor: Color(0xFFF7F5F4),
        lidLineColor: Color(0xFF4A6C8C),
        parts: <WgPetPart>[
          WgPetPart(
            WgPetPartId.tail,
            Rect.fromLTRB(0.030, 0.335, 0.325, 0.795),
            Offset(0.300, 0.665),
          ),
          WgPetPart(
            WgPetPartId.earL,
            Rect.fromLTRB(0.280, 0.050, 0.505, 0.290),
            Offset(0.378, 0.272),
            z: 2,
          ),
          WgPetPart(
            WgPetPartId.earR,
            Rect.fromLTRB(0.610, 0.035, 0.822, 0.275),
            Offset(0.716, 0.258),
            z: 2,
          ),
          WgPetPart(
            WgPetPartId.pawL,
            Rect.fromLTRB(0.585, 0.750, 0.835, 0.915),
            Offset(0.710, 0.802),
            z: 3,
          ),
          WgPetPart(
            WgPetPartId.bell,
            Rect.fromLTRB(0.600, 0.560, 0.740, 0.730),
            Offset(0.668, 0.575),
            z: 3,
          ),
          WgPetPart(
            WgPetPartId.eyeL,
            Rect.fromLTRB(0.418, 0.286, 0.595, 0.487),
            Offset(0.506, 0.386),
            z: 4,
          ),
          WgPetPart(
            WgPetPartId.eyeR,
            Rect.fromLTRB(0.645, 0.276, 0.805, 0.468),
            Offset(0.725, 0.372),
            z: 4,
          ),
        ],
      );

    case WordGuardPetId.gecko:
      return const WgPetRig(
        fit: 1.08,
        lidColor: Color(0xFF4E7A33),
        lidLineColor: Color(0xFF22400F),
        parts: <WgPetPart>[
          WgPetPart(
            WgPetPartId.tail,
            Rect.fromLTRB(0.615, 0.465, 0.885, 0.835),
            Offset(0.662, 0.625),
          ),
          WgPetPart(
            WgPetPartId.earL,
            Rect.fromLTRB(0.272, 0.030, 0.448, 0.235),
            Offset(0.352, 0.216),
            z: 2,
          ),
          WgPetPart(
            WgPetPartId.earR,
            Rect.fromLTRB(0.490, 0.022, 0.668, 0.222),
            Offset(0.572, 0.202),
            z: 2,
          ),
          WgPetPart(
            WgPetPartId.pawL,
            Rect.fromLTRB(0.405, 0.465, 0.595, 0.695),
            Offset(0.520, 0.520),
            z: 3,
          ),
          WgPetPart(
            WgPetPartId.footL,
            Rect.fromLTRB(0.150, 0.845, 0.320, 0.960),
            Offset(0.235, 0.880),
            z: 3,
          ),
          WgPetPart(
            WgPetPartId.footR,
            Rect.fromLTRB(0.455, 0.840, 0.625, 0.960),
            Offset(0.540, 0.880),
            z: 3,
          ),
          WgPetPart(
            WgPetPartId.eyeL,
            Rect.fromLTRB(0.155, 0.165, 0.345, 0.395),
            Offset(0.250, 0.282),
            z: 4,
          ),
          WgPetPart(
            WgPetPartId.eyeR,
            Rect.fromLTRB(0.485, 0.155, 0.655, 0.380),
            Offset(0.570, 0.268),
            z: 4,
          ),
        ],
      );

    case WordGuardPetId.ember:
      return const WgPetRig(
        fit: 1.16,
        lidColor: Color(0xFFED7132),
        lidLineColor: Color(0xFF6E2E0C),
        parts: <WgPetPart>[
          WgPetPart(
            WgPetPartId.tail,
            Rect.fromLTRB(0.065, 0.605, 0.265, 0.875),
            Offset(0.238, 0.700),
          ),
          WgPetPart(
            WgPetPartId.crest,
            Rect.fromLTRB(0.345, 0.025, 0.665, 0.305),
            Offset(0.505, 0.300),
            z: 2,
          ),
          WgPetPart(
            WgPetPartId.earL,
            Rect.fromLTRB(0.232, 0.212, 0.375, 0.370),
            Offset(0.302, 0.352),
            z: 2,
          ),
          WgPetPart(
            WgPetPartId.earR,
            Rect.fromLTRB(0.610, 0.208, 0.770, 0.365),
            Offset(0.692, 0.348),
            z: 2,
          ),
          WgPetPart(
            WgPetPartId.armL,
            Rect.fromLTRB(0.230, 0.605, 0.375, 0.835),
            Offset(0.302, 0.652),
            z: 3,
          ),
          WgPetPart(
            WgPetPartId.armR,
            Rect.fromLTRB(0.665, 0.595, 0.805, 0.825),
            Offset(0.738, 0.642),
            z: 3,
          ),
          WgPetPart(
            WgPetPartId.footL,
            Rect.fromLTRB(0.330, 0.845, 0.460, 0.955),
            Offset(0.395, 0.880),
            z: 3,
          ),
          WgPetPart(
            WgPetPartId.footR,
            Rect.fromLTRB(0.540, 0.840, 0.670, 0.955),
            Offset(0.605, 0.880),
            z: 3,
          ),
          WgPetPart(
            WgPetPartId.eyeL,
            Rect.fromLTRB(0.325, 0.340, 0.445, 0.480),
            Offset(0.385, 0.410),
            z: 4,
          ),
          WgPetPart(
            WgPetPartId.eyeR,
            Rect.fromLTRB(0.580, 0.335, 0.700, 0.475),
            Offset(0.640, 0.405),
            z: 4,
          ),
        ],
      );

    case WordGuardPetId.catNight:
      return const WgPetRig(
        fit: 0.96,
        lidColor: Color(0xFF0C0709),
        lidLineColor: Color(0xFF6E8FA8),
        parts: <WgPetPart>[
          WgPetPart(
            WgPetPartId.tail,
            Rect.fromLTRB(0.655, 0.265, 0.925, 0.645),
            Offset(0.700, 0.592),
          ),
          WgPetPart(
            WgPetPartId.earL,
            Rect.fromLTRB(0.148, 0.030, 0.338, 0.258),
            Offset(0.240, 0.236),
            z: 2,
          ),
          WgPetPart(
            WgPetPartId.earR,
            Rect.fromLTRB(0.455, 0.048, 0.665, 0.265),
            Offset(0.560, 0.248),
            z: 2,
          ),
          WgPetPart(
            WgPetPartId.pawL,
            Rect.fromLTRB(0.395, 0.725, 0.595, 0.925),
            Offset(0.495, 0.762),
            z: 3,
          ),
          WgPetPart(
            WgPetPartId.bell,
            Rect.fromLTRB(0.225, 0.535, 0.355, 0.695),
            Offset(0.290, 0.562),
            z: 3,
          ),
          WgPetPart(
            WgPetPartId.eyeL,
            Rect.fromLTRB(0.125, 0.258, 0.295, 0.455),
            Offset(0.210, 0.357),
            z: 4,
          ),
          WgPetPart(
            WgPetPartId.eyeR,
            Rect.fromLTRB(0.335, 0.252, 0.495, 0.440),
            Offset(0.415, 0.347),
            z: 4,
          ),
        ],
      );
  }
}
