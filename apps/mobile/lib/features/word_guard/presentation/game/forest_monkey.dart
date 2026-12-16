import 'dart:math';
import 'package:flutter/material.dart';

/// Original golden snub-nosed monkey with a jade scarf and a cloud tail.
class ForestMonkey extends StatelessWidget {
  const ForestMonkey({super.key, this.size = 44, this.attack = 0});
  final double size;
  final int attack;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    key: ValueKey(attack),
    tween: Tween(begin: 0, end: 1),
    duration: Duration(
      milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 360,
    ),
    builder: (_, t, child) => Transform.translate(
      offset: Offset(0, -size * .24 * sin(pi * t)),
      child: Transform.rotate(angle: .23 * sin(2 * pi * t), child: child),
    ),
    child: CustomPaint(size: Size.square(size), painter: const _MonkeyArt()),
  );
}

class _MonkeyArt extends CustomPainter {
  const _MonkeyArt();
  @override
  void paint(Canvas c, Size size) {
    c.save();
    c.scale(size.width / 64);
    const cocoa = Color(0xff542544);
    const amber = Color(0xffffa329);
    const cream = Color(0xffffe4a8);
    final p = Paint()..strokeCap = StrokeCap.round;
    void oval(double x, double y, double w, double h, Color color) {
      c.drawOval(
        Rect.fromCenter(center: Offset(x, y), width: w, height: h),
        p
          ..style = PaintingStyle.fill
          ..color = color,
      );
    }

    final tail = Path()
      ..moveTo(37, 52)
      ..cubicTo(65, 68, 67, 31, 52, 42)
      ..quadraticBezierTo(49, 49, 56, 48);
    for (final width in [8.0, 4.0]) {
      c.drawPath(
        tail,
        p
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..color = width == 8 ? cocoa : amber,
      );
    }
    oval(31, 49, 31, 28, cocoa);
    oval(31, 49, 25, 23, amber);
    oval(31, 50, 15, 17, cream);
    for (final x in [9.0, 53.0]) {
      oval(x, 28, 18, 21, cocoa);
      oval(x, 28, 13, 15, const Color(0xffff9279));
    }
    oval(31, 42, 36, 12, const Color(0xff00bbac));
    oval(31, 24, 49, 42, cocoa);
    oval(31, 24, 44, 37, amber);
    oval(30, 8, 12, 16, amber);
    for (final x in [22.0, 40.0]) {
      oval(x, 26, 22, 24, cream);
      oval(x, 25, 8, 11, cocoa);
      oval(x + 1, 23, 3, 4, Colors.white);
    }
    oval(31, 34, 23, 13, cream);
    oval(31, 34, 8, 6, cocoa);
    oval(31, 36, 5, 2, const Color(0xffff7792));
    oval(31, 45, 7, 7, const Color(0xffffea51));
    c.restore();
  }

  @override
  bool shouldRepaint(_MonkeyArt oldDelegate) => false;
}
