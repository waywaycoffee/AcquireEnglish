import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'mochu_media.dart';

/// Painted behind the entire HUD. The lane still owns the exact hit sprites.
class ForestBurst extends CustomPainter {
  ForestBurst(
    this.clock,
    this.start,
    this.tint,
    this.sheets, {
    double? flashStart,
  }) : flashStart = flashStart ?? start,
       super(repaint: clock);

  static const double duration = .96;
  final ValueNotifier<double> clock;
  final double start;
  final double flashStart;
  final Color tint;
  final Map<String, ui.Image> sheets;

  @override
  void paint(Canvas canvas, Size size) {
    final double age = clock.value - start;
    if (age < 0 || age >= duration || size.isEmpty) return;
    final ui.Rect bounds = Offset.zero & size;
    final ui.Offset center = size.center(Offset.zero);
    final double reach = center.distance;
    final double flare = (age / .12).clamp(0.0, 1.0);
    final double wave = Curves.easeOutCubic.transform(
      ((age - .08) / .78).clamp(0.0, 1.0),
    );
    final double fade = flare * (1 - age / duration);
    const ui.Color ice = Color(0xff72faff);
    final ui.Paint pen = Paint()..strokeCap = StrokeCap.round;
    canvas.save();
    canvas.clipRect(bounds);
    canvas.drawRect(
      bounds,
      Paint()
        ..shader = ui.Gradient.radial(
          center,
          reach,
          <ui.Color>[
            Colors.transparent,
            tint.withValues(alpha: fade * .34),
            ice.withValues(alpha: fade * .68),
          ],
          <double>[0, .68, 1],
        ),
    );
    final ui.Image? image = sheets['aurora'];
    if (image != null) {
      canvas.drawImageRect(
        image,
        forestFrame(image, age / duration),
        Rect.fromCircle(
          center: center,
          radius: size.longestSide * (.42 + .29 * wave),
        ),
        Paint()
          ..filterQuality = FilterQuality.low
          ..color = Colors.white.withValues(alpha: .72 * fade),
      );
    }
    // A converging fan becomes an outward spray on impact.
    for (int i = 0; i < 42; i++) {
      final ui.Offset dir = Offset.fromDirection(i * 2.39996 + wave * .14);
      final double depth = .55 + (i * 17 % 23) / 46;
      final double r = reach * depth * (.09 + .82 * (1 - flare) + wave);
      final double length = reach * (.04 + .22 * (1 - wave)) * depth;
      canvas.drawLine(
        center + dir * r,
        center + dir * (r + length),
        pen
          ..strokeWidth = i % 4 == 0 ? 3 : 1
          ..color = (i.isEven ? ice : Colors.white).withValues(
            alpha: fade * depth,
          ),
      );
    }
    pen.style = PaintingStyle.stroke;
    for (final double scale in <double>[1.0, .76]) {
      canvas.drawCircle(
        center,
        reach * wave * scale,
        pen
          ..strokeWidth = (1 - wave) * 7 + 1
          ..color = (scale == 1 ? Colors.white : tint).withValues(
            alpha: fade * .85,
          ),
      );
    }
    final double width = size.shortestSide * (.015 + .22 * fade * fade);
    canvas.drawRect(
      bounds,
      Paint()
        ..shader = ui.Gradient.linear(
          center.translate(-width, 0),
          center.translate(width, 0),
          <ui.Color>[
            Colors.transparent,
            tint.withValues(alpha: fade * .5),
            Colors.white.withValues(alpha: fade),
            ice.withValues(alpha: fade * .5),
            Colors.transparent,
          ],
          <double>[0, .41, .5, .59, 1],
        ),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(ForestBurst oldDelegate) =>
      oldDelegate.start != start ||
      oldDelegate.tint != tint ||
      oldDelegate.clock != clock ||
      oldDelegate.sheets != sheets;
}

/// One warm exposure pulse above the HUD, independent of atlas availability.
class ForestFlash extends CustomPainter {
  ForestFlash(this.burst) : super(repaint: burst.clock);
  final ForestBurst burst;

  @override
  void paint(Canvas canvas, Size size) {
    final age = burst.clock.value - burst.flashStart;
    if (age <= 0 || age >= .32) return;
    final exposure = age < .08
        ? age / .08
        : 1 - Curves.easeOutQuad.transform(((age - .08) / .24).clamp(0.0, 1.0));
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..color = const Color(0xfffff7e6).withValues(alpha: .60 * exposure),
    );
  }

  @override
  bool shouldRepaint(ForestFlash oldDelegate) => oldDelegate.burst != burst;
}
