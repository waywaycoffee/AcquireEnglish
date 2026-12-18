part of '../wg_rush_battle_screen.dart';

/// One transparent canvas under the actors. No full-screen compositing or
/// blurred, filled shadows. Animation ticks never rebuild the game HUD.
class _BattleFxPainter extends CustomPainter {
  _BattleFxPainter(this.battle) : super(repaint: battle._fxTime);

  final _WgRushBattleScreenState battle;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    final Paint pen = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    final double now = battle._fxTime.value;
    final bool quiet = battle._quietFx;
    final Offset pet = Offset(size.width * .5, size.height * .82);
    final double phase = quiet ? 0 : now;
    if (battle._shieldUntil > battle._clock ||
        battle._rapidUntil > battle._clock ||
        battle._thornUntil > battle._clock) {
      final color = battle._shieldUntil > battle._clock
          ? const Color(0xFF62FECB)
          : battle._rapidUntil > battle._clock
          ? BrandPalette.gold
          : BrandPalette.candy;
      _light(canvas, pet, color, 66 + 4 * sin(phase * 5), .54);
      for (int j = 0; j < 7; j++) {
        final t = (j / 7 + phase * .8) % 1;
        final base = pet + Offset((j - 3) * 13.0, 39 - t * 74);
        canvas.drawLine(
          base,
          base - Offset(0, 10 * t),
          pen
            ..color = color.withValues(alpha: sin(t * pi) * .9)
            ..strokeWidth = 2,
        );
      }
    }
    for (final _Mob m in battle._mobs) {
      final bool frozen = m.slowUntil > battle._clock;
      final bool armored = m.kind == _MobKind.shield && m.hp * 2 > m.maxHp;
      final bool summoning = m.kind == _MobKind.summon && m.age > 2;
      final charging = (m.ranged || (m.boss && m.charge > 0)) && !m.fired;
      if (!frozen && !armored && !summoning && !charging) continue;
      final Offset center = Offset(
        m.x * size.width,
        battle._targetY(m) * size.height,
      );
      final double r = (m.boss ? 68.0 : 36.0) + sin(phase * 6) * 2;
      if (charging) {
        final warning = frozen || battle._chillUntil > battle._clock
            ? const Color(0xff7cdfff)
            : const Color(0xffff724f);
        final ring = Rect.fromCircle(center: center, radius: r);
        pen
          ..strokeWidth = 2
          ..color = warning.withValues(alpha: .65);
        canvas.drawCircle(center, r, pen);
        if (m.charge > 0) {
          canvas.drawLine(center, pet, pen..strokeWidth = 1.3);
          canvas.drawArc(
            ring,
            -pi / 2,
            2 * pi * m.charge,
            false,
            pen
              ..strokeWidth = 4
              ..color = warning,
          );
        }
      }
      if (!frozen && !armored && !summoning) continue;
      pen
        ..strokeWidth = 2.5
        ..color = frozen
            ? const Color(0xE891E9FF)
            : armored
            ? const Color(0xE8FFC461)
            : const Color(0xE89EFF97);
      _light(canvas, center, pen.color, r * 1.45, .52);
    }
    final List<_Pulse> rings = battle._pulses;
    for (
      int i = max(0, rings.length - (quiet ? 3 : 12));
      i < rings.length;
      i++
    ) {
      final _Pulse p = rings[i];
      final Offset center = Offset(p.x * size.width, p.y * size.height);
      final double t = 1 - p.life;
      final double fade = p.life * p.life;
      final double limit = p.skill == WgSkillId.wordBurst
          ? size.shortestSide * .58
          : min(130.0, size.shortestSide * .32);
      final double radius =
          min(limit, p.radius * size.shortestSide) * (.14 + .86 * (1 - fade));
      final bool large = p.radius >= .25;
      _light(canvas, center, p.color, radius * 1.65, .62 * p.life);
      if (quiet) continue;
      if (p.skill != null) {
        final ui.Image? sheet = battle._sheets[p.skill!.name];
        // Keep each cast recognizable around the sprite, even on a cache miss.
        if (sheet == null || large || p.skill != WgSkillId.chainBolt) {
          paintSkillMotion(
            canvas,
            p.skill!,
            center,
            sheet == null ? radius : radius * 1.42,
            t,
            p.color,
          );
        }
        if (sheet != null) {
          final double reach = min(
            size.shortestSide * (p.skill == WgSkillId.wordBurst ? .72 : .46),
            max(54.0, p.radius * size.shortestSide * 1.35),
          );
          canvas.drawImageRect(
            sheet,
            forestFrame(sheet, t),
            Rect.fromCircle(center: center, radius: reach),
            Paint()
              ..filterQuality = FilterQuality.low
              ..color = Colors.white.withValues(alpha: min(.92, p.life * 5)),
          );
        }
      }
      final int count = large ? 12 : 6;
      for (int j = 0; j < count; j++) {
        final double angle = j * 2 * pi / count + p.x * 13;
        final Offset dir = Offset.fromDirection(angle);
        final Offset end =
            center +
            dir * (radius * (.72 + .13 * (j % 3))) +
            Offset(0, 17 * t * t);
        pen
          ..strokeWidth = .7 + p.life * 1.8
          ..color = Color.lerp(
            p.color,
            Colors.white,
            j.isEven ? .72 : .14,
          )!.withValues(alpha: .94 * p.life);
        if (p.skill == WgSkillId.healPulse) {
          final Offset pos = end.translate(0, -45 * t);
          canvas.drawLine(pos.translate(-3, 0), pos.translate(3, 0), pen);
          canvas.drawLine(pos.translate(0, -3), pos.translate(0, 3), pen);
          continue;
        }
        if (p.skill == WgSkillId.frostNova) {
          for (final double side in <double>[-.6, .6]) {
            canvas.drawLine(
              end - dir * 4,
              end - Offset.fromDirection(angle + side, 10),
              pen,
            );
          }
        }
        canvas.drawLine(end - dir * ((large ? 13 : 7) * fade), end, pen);
      }
    }
    for (final _Beam b in battle._beams) {
      final Offset a = Offset(b.x1 * size.width, b.y1 * size.height);
      final Offset z = Offset(b.x2 * size.width, b.y2 * size.height);
      final Offset d = z - a;
      if (d.distance < 1) continue;
      final Offset normal = Offset(-d.dy, d.dx) / d.distance;
      final Path bolt = Path()..moveTo(a.dx, a.dy);
      for (int j = 1; j < 8; j++) {
        final Offset pt =
            a +
            d * (j / 8) +
            normal *
                (quiet
                    ? 0.0
                    : sin(j * 8.3 + now * 26) *
                          min(7.0, d.distance * .09) *
                          b.life);
        bolt.lineTo(pt.dx, pt.dy);
      }
      bolt.lineTo(z.dx, z.dy);
      final charged = b.chain && !quiet;
      if (charged) {
        canvas.drawPath(
          bolt,
          pen
            ..strokeWidth = 12
            ..color = const Color(0xFF26105B).withValues(alpha: .58 * b.life),
        );
      }
      canvas.drawPath(
        bolt,
        pen
          ..strokeWidth = charged ? 7 : 5
          ..color = b.color.withValues(alpha: (charged ? .92 : .38) * b.life),
      );
      canvas.drawPath(
        bolt,
        pen
          ..strokeWidth = charged ? 3 : 1.6
          ..color = Colors.white.withValues(alpha: b.life),
      );
    }
    for (final _Bullet b in battle._bullets) {
      final Offset velocity =
          Offset(b.vx * size.width, b.vy * size.height) * b.speed;
      final Offset tip =
          Offset(b.x * size.width, b.y * size.height) +
          velocity * battle._motion.remainder;
      final Offset dir = velocity / max(1.0, velocity.distance);
      final Color tint = b.manual ? BrandPalette.candy : BrandPalette.gold;
      if (!quiet) {
        _light(canvas, tip, tint, b.manual ? 28 : 19, .86);
        final comet = battle._sheets['comet'];
        if (comet != null) {
          canvas.save();
          canvas.translate(tip.dx, tip.dy);
          canvas.rotate(dir.direction + pi / 2);
          final side = b.manual ? 70.0 : 52.0;
          _flash(
            canvas,
            comet,
            Offset(0, side * .26),
            side * .5,
            (now * 1.6) % 1,
            1,
          );
          canvas.restore();
        }
      }
      for (int j = quiet ? 1 : 4; j > 0; j--) {
        canvas.drawLine(
          tip - dir * (j * 6.0),
          tip - dir * ((j - 1) * 6.0),
          pen
            ..strokeWidth = 7.0 - j
            ..color = tint.withValues(alpha: (5 - j) * .21),
        );
      }
      canvas.drawLine(
        tip - dir * 4,
        tip,
        pen
          ..strokeWidth = 3
          ..color = Colors.white,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BattleFxPainter oldDelegate) =>
      oldDelegate.battle != battle;
}

class _Impact {
  const _Impact(
    this.x,
    this.y,
    this.start, {
    required this.boss,
    required this.strong,
  });
  final double x;
  final double y;
  final double start;
  final bool boss;
  final bool strong;
  double get duration => strong ? .36 : .21;
}

double _centerY(double y, bool boss, Size size) =>
    laneY(y, size.height, boss: boss) * size.height;

/// Each pair is a cached sprite and its independent, upright wordplate.
class _MobMotion extends FlowDelegate {
  _MobMotion(this.battle) : super(repaint: battle._fxTime);
  final _WgRushBattleScreenState battle;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      constraints.loosen();

  @override
  void paintChildren(FlowPaintingContext context) {
    final Size size = context.size;
    final double now = battle._fxTime.value;
    final int count = context.childCount ~/ 2;
    final _Mob? focus = battle._focusMob();
    int focusIndex = -1;
    for (int k = 0; k < count; k++) {
      if (identical(battle._mobs[k], focus)) {
        focusIndex = k;
        break;
      }
    }
    final List<int> order = <int>[
      for (int k = 0; k < count; k++)
        if (k != focusIndex) k,
      if (focusIndex >= 0) focusIndex,
    ];

    // Pass 1: draw sprites, remember where each wordplate wants to sit.
    final List<double> labelLeft = List<double>.filled(count, 0);
    final List<double> labelTop = List<double>.filled(count, 0);
    final List<double> labelW = List<double>.filled(count, 0);
    final List<double> labelH = List<double>.filled(count, 0);
    for (int k = 0; k < count; k++) {
      final int i = k * 2;
      final _Mob m = battle._mobs[k];
      final Size body = context.getChildSize(i)!;
      final Size label = context.getChildSize(i + 1)!;
      final double x = m.x * size.width;
      final double y = _centerY(
        m.progress + m.velocity * battle._motion.remainder,
        m.boss,
        size,
      );
      final double kick = battle._quietFx
          ? 0
          : battleRecoil(now - m.lastHit) * (m.skillHit ? 1.42 : 1.0);
      final double beat = battle._quietFx
          ? 0
          : sin(now * (m.boss ? 3.4 : 6.2) + m.x * 9);
      final (double lift, double squash, double sway) = switch (m.kind) {
        _MobKind.moth => (beat * 6, 0.0, beat * .055),
        _MobKind.flyer => (beat * 9, beat * .04, beat * .13),
        _MobKind.shield => (beat.abs() * 2, 0.0, beat * .035),
        _MobKind.split => (beat.abs() * 7, beat * .13, beat * .05),
        _MobKind.heal => (beat * 3, beat * .07, beat * .08),
        _MobKind.summon => (beat * 6, 0.0, beat * .025),
        _MobKind.slime => (beat.abs() * 5, beat * .085, beat * .05),
        _MobKind.boss => (beat * 4, beat * .025, beat * .025),
      };
      context.paintChild(
        i,
        transform: Matrix4.identity()
          ..translateByDouble(x, y - lift - kick * (m.boss ? 6 : 14), 0, 1)
          ..rotateZ(sway + kick * (m.x > .5 ? .12 : -.12))
          ..scaleByDouble(
            1 + .19 * kick + squash,
            1 - .10 * kick - squash,
            1,
            1,
          )
          ..translateByDouble(-body.width / 2, -body.height / 2, 0, 1),
      );
      labelW[k] = label.width;
      labelH[k] = label.height;
      labelLeft[k] = (x - label.width / 2).clamp(
        0.0,
        max(0.0, size.width - label.width),
      );
      labelTop[k] = y - lift - body.height / 2 - label.height - 2;
    }

    // Pass 2: resolve wordplate collisions. The focused word keeps its own
    // spot; every other plate that would collide is nudged above the one it
    // hits, so long words on neighbouring lanes stay fully readable.
    final List<Rect> placed = <Rect>[];
    final List<int> remaining = <int>[
      for (final int k in order)
        if (k != focusIndex) k,
    ]..sort((int a, int b) => labelTop[a].compareTo(labelTop[b]));
    final List<int> layoutOrder = <int>[
      if (focusIndex >= 0) focusIndex,
      ...remaining,
    ];
    for (final int k in layoutOrder) {
      final double w = labelW[k];
      final double h = labelH[k];
      final double l = labelLeft[k];
      double t = labelTop[k];
      final double minTop = 2;
      final double maxTop = max(minTop, size.height - h - 2);
      for (int iter = 0; iter < 12; iter++) {
        bool moved = false;
        for (final Rect r in placed) {
          if (l < r.right + 1 && r.left < l + w + 1) {
            if (t < r.bottom + 2 && r.top - 2 < t + h) {
              final double above = r.top - 2 - h;
              t = above >= minTop ? above : r.bottom + 2;
              moved = true;
            }
          }
        }
        t = t.clamp(minTop, maxTop);
        if (!moved) break;
      }
      labelTop[k] = t;
      placed.add(Rect.fromLTWH(l, t, w, h));
    }

    // Pass 3: draw plates in layout order so the focused word sits on top.
    for (final int k in layoutOrder) {
      context.paintChild(
        k * 2 + 1,
        transform: Matrix4.translationValues(labelLeft[k], labelTop[k], 0),
      );
    }
  }

  @override
  bool shouldRepaint(_MobMotion oldDelegate) => true;
}

class _SparkPainter extends CustomPainter {
  _SparkPainter(this.battle) : super(repaint: battle._fxTime);
  final _WgRushBattleScreenState battle;
  @override
  void paint(Canvas canvas, Size size) {
    if (battle._quietFx || battle._impacts.isEmpty) return;
    final double now = battle._fxTime.value;
    final Paint pen = Paint()..strokeCap = StrokeCap.round;

    for (final _Impact hit in battle._impacts) {
      final double u = ((now - hit.start) / hit.duration).clamp(0.0, 1.0);
      final double fade = 1 - u;
      final Offset center = Offset(
        hit.x * size.width,
        _centerY(hit.y, hit.boss, size),
      );
      final int rays = hit.strong ? 9 : 5;
      final double reach = hit.boss
          ? 78
          : hit.strong
          ? 52
          : 36;
      // Keep the white core legible against the sunny center lane.
      final ring = reach * (.22 + .74 * (1 - fade * fade));
      pen.style = PaintingStyle.stroke;
      canvas.drawCircle(
        center,
        ring,
        pen
          ..strokeWidth = (hit.strong ? 9 : 5) * fade + 1
          ..color = const Color(0xFF852A12).withValues(alpha: .76 * fade),
      );
      canvas.drawCircle(
        center,
        ring,
        pen
          ..strokeWidth = (hit.strong ? 5 : 2) * fade
          ..color = Colors.white.withValues(alpha: fade),
      );
      _light(canvas, center, BrandPalette.gold, reach * 1.35, fade * .9);
      _flash(
        canvas,
        battle._sheets['strike'],
        center,
        reach * (.65 + .55 * u),
        u,
        1 - u * u,
      );
      for (int j = 0; j < rays; j++) {
        final Offset direction = Offset.fromDirection(
          hit.start * 11 + j * 2 * pi / rays,
        );
        final double r = reach * (1 - fade * fade) * (j.isEven ? 1 : .8);
        canvas.drawLine(
          center + direction * (r + 8),
          center + direction * (r + 8 + fade * 20),
          pen
            ..strokeWidth = 1 + fade * 3
            ..color = (j.isEven ? Colors.white : BrandPalette.gold).withValues(
              alpha: fade,
            ),
        );
      }
    }
  }

  @override
  bool shouldRepaint(_SparkPainter oldDelegate) => oldDelegate.battle != battle;
}

class _WordMotion extends FlowDelegate {
  _WordMotion(this.battle) : super(repaint: battle._fxTime);
  final _WgRushBattleScreenState battle;
  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      constraints.loosen();
  @override
  void paintChildren(FlowPaintingContext context) {
    final Size size = context.size;
    for (int i = 0; i < context.childCount; i++) {
      final _FloatText f = battle._floats[i];
      final double t = (f.life - battle._motion.remainder * .85).clamp(
        0.0,
        1.0,
      );
      final double width = context.getChildSize(i)!.width;
      final double dx = (f.x * size.width - width / 2).clamp(
        0.0,
        max(0.0, size.width - width),
      );
      final double lift = battle._quietFx ? 0 : 44 * (1 - t * t);
      context.paintChild(
        i,
        transform: Matrix4.translationValues(dx, f.y * size.height - lift, 0),
        opacity: min(1.0, t * 2),
      );
    }
  }

  @override
  bool shouldRepaint(_WordMotion oldDelegate) => true;
}

void _light(
  Canvas canvas,
  Offset center,
  Color color,
  double radius,
  double intensity,
) {
  if (radius <= 0 || intensity <= 0) return;
  final rect = Rect.fromCircle(center: center, radius: radius);
  canvas.drawRect(
    rect,
    Paint()
      ..shader = ui.Gradient.radial(center, radius, [
        color.withValues(alpha: intensity.clamp(0.0, 1.0)),
        color.withValues(alpha: 0),
      ])
      ..blendMode = BlendMode.screen,
  );
}

void _flash(
  Canvas canvas,
  ui.Image? sheet,
  Offset center,
  double radius,
  double t,
  double opacity,
) {
  if (sheet == null || radius <= 0) return;
  canvas.drawImageRect(
    sheet,
    forestFrame(sheet, t),
    Rect.fromCircle(center: center, radius: radius),
    Paint()
      ..filterQuality = FilterQuality.low
      ..blendMode = BlendMode.screen
      ..color = Colors.white.withValues(alpha: opacity.clamp(0.0, 1.0)),
  );
}
