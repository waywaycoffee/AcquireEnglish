import 'dart:math';

import 'package:flutter/material.dart';

import '../wg_skills.dart';

/// Live effects use the battle clock and the actual target coordinates.
void paintSkillMotion(
  Canvas canvas,
  WgSkillId skill,
  Offset center,
  double radius,
  double t,
  Color color,
) {
  final double fade = (1 - t).clamp(0, 1);
  final Paint pen = Paint()
    ..color = color.withValues(alpha: fade)
    ..strokeWidth = 2.5
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..style = PaintingStyle.stroke;
  canvas.save();
  canvas.translate(center.dx, center.dy);
  switch (skill) {
    case WgSkillId.meteor:
      final double distance = max(0, 1 - t * 3.6);
      final Offset rock = Offset(-68, -150) * distance;
      for (int i = -1; i <= 1; i++) {
        canvas.drawLine(
          rock.translate(i * 6, 0),
          rock.translate(-24 + i * 8, -55) * (1 - t),
          pen..strokeWidth = i == 0 ? 9 : 3,
        );
      }
      canvas.drawCircle(rock, 15 * fade, pen..style = PaintingStyle.fill);
      canvas.drawCircle(
        rock,
        9 * fade,
        pen..color = Colors.white.withValues(alpha: fade),
      );
    case WgSkillId.frostNova:
    case WgSkillId.thornRing:
      final bool frost = skill == WgSkillId.frostNova;
      final int n = frost ? 6 : 10;
      for (int i = 0; i < n; i++) {
        canvas.rotate(2 * pi / n);
        final double r = radius;
        final Path prism = Path()
          ..moveTo(0, r * .56)
          ..lineTo(-5, r * .85)
          ..lineTo(frost ? 0 : 8, r + 12 * fade)
          ..lineTo(5, r * .85)
          ..close();
        canvas.drawPath(prism, pen..style = PaintingStyle.fill);
        if (frost)
          canvas.drawLine(
            Offset.zero,
            Offset(0, r * .82),
            pen..strokeWidth = 1.5,
          );
      }
    case WgSkillId.chainBolt:
      final Path arc = Path();
      for (int i = 0; i < 24; i++) {
        final Offset v = Offset.fromDirection(
          i * pi / 12 + t,
          radius * (i.isEven ? .68 : 1),
        );
        if (i == 0) {
          arc.moveTo(v.dx, v.dy);
        } else {
          arc.lineTo(v.dx, v.dy);
        }
      }
      canvas.drawPath(arc..close(), pen);
    case WgSkillId.healPulse:
      for (int i = 0; i < 6; i++) {
        final double a = i * pi / 3 + 5 * t;
        canvas.save();
        canvas.translate(cos(a) * radius, sin(a) * radius * .32 - 75 * t);
        canvas.rotate(a);
        canvas.drawPath(
          Path()
            ..moveTo(-10, 0)
            ..quadraticBezierTo(2, -10, 10, 0)
            ..quadraticBezierTo(-2, 10, -10, 0),
          pen..style = PaintingStyle.fill,
        );
        canvas.restore();
      }
    case WgSkillId.guardShield:
      for (int i = 0; i < 6; i++) {
        canvas.rotate(pi / 3);
        final Path tile = Path();
        for (int j = 0; j < 6; j++) {
          final Offset v =
              Offset.fromDirection(j * pi / 3, 13) + Offset(0, radius);
          if (j == 0) {
            tile.moveTo(v.dx, v.dy);
          } else {
            tile.lineTo(v.dx, v.dy);
          }
        }
        canvas.drawPath(tile..close(), pen);
      }
    case WgSkillId.rapidFire:
      for (int i = 0; i < 3; i++) {
        final double y = -40 - 65 * ((t * 2 + i / 3) % 1);
        canvas.drawPath(
          Path()
            ..moveTo(-14, y + 9)
            ..lineTo(0, y)
            ..lineTo(14, y + 9),
          pen..strokeWidth = 4,
        );
      }
    case WgSkillId.wordBurst:
      for (int i = 0; i < 9; i++) {
        final Offset v = Offset.fromDirection(
          i * 2 * pi / 9 + t * .4,
          radius * .88,
        );
        canvas.save();
        canvas.translate(v.dx, v.dy);
        canvas.rotate(sin(i + t * 5) * .35);
        final Path letter = switch (i % 3) {
          0 =>
            Path()
              ..moveTo(-6, 7)
              ..lineTo(0, -7)
              ..lineTo(6, 7)
              ..moveTo(-4, 2)
              ..lineTo(4, 2),
          1 =>
            Path()
              ..moveTo(-5, 7)
              ..lineTo(-5, -7)
              ..quadraticBezierTo(12, -7, -2, 0)
              ..quadraticBezierTo(13, 7, -5, 7),
          _ => Path()..addArc(const Rect.fromLTWH(-6, -7, 12, 14), .72, 4.84),
        };
        canvas.drawPath(
          letter,
          pen..color = Colors.white.withValues(alpha: fade),
        );
        canvas.restore();
      }
  }
  canvas.restore();
}
