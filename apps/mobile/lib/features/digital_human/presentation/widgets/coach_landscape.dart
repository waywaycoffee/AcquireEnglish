import 'dart:math' as math;
import 'package:flutter/material.dart';

/// A quiet background for the lesson stage. The face animates separately.
class CoachLandscape extends StatelessWidget {
  const CoachLandscape({super.key});

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: IgnorePointer(
      child: CustomPaint(
        painter: _Hills(Theme.of(context).brightness == Brightness.dark),
        child: const SizedBox.expand(),
      ),
    ),
  );
}

class _Hills extends CustomPainter {
  const _Hills(this.night);
  final bool night;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    if (size.isEmpty) return;
    final unit = math.min(w / 390, h / 255);
    final sky = night
        ? const [Color(0xff14293c), Color(0xff234451), Color(0xff285957)]
        : const [Color(0xffd8f5ff), Color(0xffeffbfc), Color(0xfffff3cb)];
    final paint = Paint();
    final frame = Offset.zero & size;
    canvas.drawRect(
      frame,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: sky,
        ).createShader(frame),
    );
    canvas.save();
    canvas.clipRect(frame);
    void cloud(double x, double y, double k) {
      canvas.save();
      canvas.translate(w * x, h * y);
      canvas.scale(unit * k);
      paint.color = night ? const Color(0x1525cfda) : const Color(0xd9ffffff);
      final path = Path()
        ..moveTo(-43, 0)
        ..cubicTo(-43, -11, -34, -17, -24, -16)
        ..cubicTo(-17, -39, 12, -39, 19, -17)
        ..cubicTo(28, -24, 40, -18, 40, -11)
        ..quadraticBezierTo(55, -12, 56, 0)
        ..close();
      canvas.drawPath(path, paint);
      canvas.restore();
    }

    final sun = Offset(w * .51, h * .34);
    final radius = unit * 19;
    paint.color = night ? const Color(0xffe8f7e9) : const Color(0xffffcf61);
    canvas.drawCircle(sun, radius, paint);
    if (night) {
      canvas.drawCircle(
        sun + Offset(7 * unit, -7 * unit),
        radius * .9,
        paint..color = const Color(0xff1e3c4a),
      );
    } else {
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.8 * unit
        ..strokeCap = StrokeCap.round;
      for (int i = 0; i < 10; i++) {
        final direction = Offset.fromDirection(i * math.pi / 5);
        canvas.drawLine(
          sun + direction * radius * 1.34,
          sun + direction * radius * 1.58,
          paint,
        );
      }
      paint.style = PaintingStyle.fill;
    }
    cloud(.02, .39, .84);
    cloud(.49, .44, .62);
    cloud(.99, .32, 1);
    cloud(.09, .69, .58);
    final far = Path()
      ..moveTo(0, h * .59)
      ..cubicTo(w * .22, h * .6, w * .34, h * .94, w * .71, h * .7)
      ..quadraticBezierTo(w * .9, h * .54, w, h * .6)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(
      far,
      paint..color = night ? const Color(0xff285057) : const Color(0xffbfe8d3),
    );
    final near = Path()
      ..moveTo(0, h * .72)
      ..cubicTo(w * .33, h * .53, w * .58, h * 1.04, w, h * .72)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(
      near,
      paint..color = night ? const Color(0xff1d414a) : const Color(0xff85d4bb),
    );
    for (final side in [0, 1]) {
      canvas.save();
      canvas.translate(side * w, h * .91);
      canvas.scale(side == 1 ? -unit : unit, unit);
      for (final (x, y, r) in const [
        (0.0, -20.0, 32.0),
        (30.0, -7.0, 26.0),
        (59.0, 2.0, 18.0),
      ]) {
        canvas.drawCircle(
          Offset(x, y),
          r,
          paint
            ..color = night ? const Color(0xff16393e) : const Color(0xff52b8a4),
        );
      }
      for (final (x, y) in const [(13.0, -32.0), (33.0, -13.0), (61.0, -2.0)]) {
        for (int k = 0; k < 5; k++) {
          canvas.drawCircle(
            Offset(x, y) + Offset.fromDirection(k * math.pi * .4, 3.1),
            2.3,
            paint..color = const Color(0xd9ffffff),
          );
        }
        canvas.drawCircle(
          Offset(x, y),
          2.3,
          paint..color = const Color(0xffffc151),
        );
      }
      canvas.restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Hills oldDelegate) => night != oldDelegate.night;
}
