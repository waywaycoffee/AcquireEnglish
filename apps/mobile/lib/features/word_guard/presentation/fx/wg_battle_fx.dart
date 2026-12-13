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
    if (battle._shieldUntil > battle._clock) {
      final Rect halo = Rect.fromCircle(
        center: pet,
        radius: 53 + sin(phase * 4),
      );
      for (int j = 0; j < 6; j++) {
        canvas.drawArc(
          halo,
          phase * 1.4 + j * pi / 3,
          .91,
          false,
          pen
            ..color = const Color(0xD874EEC0)
            ..strokeWidth = 3,
        );
      }
    }
    if (battle._thornUntil > battle._clock) {
      for (int j = 0; j < 10; j++) {
        final double a = j * pi / 5 - phase * 1.7;
        final Offset start = pet + Offset.fromDirection(a - .16, 43);
        final Offset tip = pet + Offset.fromDirection(a, 51);
        final Offset end = pet + Offset.fromDirection(a + .06, 43);
        canvas.drawPath(
          Path()
            ..moveTo(start.dx, start.dy)
            ..lineTo(tip.dx, tip.dy)
            ..lineTo(end.dx, end.dy),
          pen
            ..color = const Color(0xF4FF83B5)
            ..strokeWidth = 2,
        );
      }
    }
    if (battle._rapidUntil > battle._clock) {
      for (int j = 0; j < 3; j++) {
        canvas.drawArc(
          Rect.fromCircle(center: pet, radius: 41),
          phase * 6 + j * 2 * pi / 3,
          .82,
          false,
          pen
            ..color = const Color(0xFFFFD166)
            ..strokeWidth = 3,
        );
      }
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
      final double limit = min(130.0, size.shortestSide * .32);
      final double radius =
          min(limit, p.radius * size.shortestSide) * (.14 + .86 * (1 - fade));
      final bool large = p.radius >= .25;
      final Rect rim = Rect.fromCircle(center: center, radius: radius);
      pen
        ..strokeWidth = 1 + 2 * p.life
        ..color = p.color.withValues(alpha: .76 * p.life);
      for (int j = 0; j < 3; j++) {
        canvas.drawArc(
          rim,
          j * 2 * pi / 3 + (quiet ? 0 : t * 1.7),
          1.62,
          false,
          pen,
        );
      }
      if (quiet) continue;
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
      canvas.drawPath(
        bolt,
        pen
          ..strokeWidth = 5
          ..color = b.color.withValues(alpha: .38 * b.life),
      );
      canvas.drawPath(
        bolt,
        pen
          ..strokeWidth = 1.6
          ..color = Colors.white.withValues(alpha: b.life),
      );
    }
    for (final _Bullet b in battle._bullets) {
      final Offset velocity =
          Offset(b.vx * size.width, b.vy * size.height) * b.speed;
      final Offset tip =
          Offset(b.x * size.width, b.y * size.height) + velocity * battle._acc;
      final Offset dir = velocity / max(1.0, velocity.distance);
      final Color tint = b.manual ? BrandPalette.candy : BrandPalette.gold;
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
