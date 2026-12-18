import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../audio/reward_preferences.dart';

/// Short, local celebration. The medal bitmap stays cached during the burst.
enum PrizeStyle { classic, medal, ticket }

class PrizeBurst extends StatelessWidget {
  const PrizeBurst({
    required this.child,
    this.style = PrizeStyle.classic,
    super.key,
  });
  final Widget child;
  final PrizeStyle style;
  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context) || RewardPreferences.reduced)
      return child;
    return TweenAnimationBuilder<double>(
      duration: Duration(
        milliseconds: switch (style) {
          PrizeStyle.medal => 820,
          PrizeStyle.ticket => 640,
          PrizeStyle.classic => 880,
        },
      ),
      tween: Tween(begin: 0.0, end: 1.0),
      child: RepaintBoundary(child: child),
      builder: (context, t, art) {
        final k = Curves.easeOutBack.transform((t / .65).clamp(0.0, 1.0));
        return RepaintBoundary(
          child: CustomPaint(
            painter: _Rays(t),
            foregroundPainter: style == PrizeStyle.classic ? null : _Glint(t),
            child: Transform.translate(
              offset: Offset(0, style == PrizeStyle.ticket ? 36 * (1 - k) : 0),
              child: Transform.rotate(
                angle:
                    (1 - k) *
                    switch (style) {
                      PrizeStyle.classic => 0.0,
                      PrizeStyle.medal => -.45,
                      PrizeStyle.ticket => -.12,
                    },
                child: Transform.scale(scale: .55 + .45 * k, child: art),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Rays extends CustomPainter {
  const _Rays(this.t);
  final double t;
  @override
  void paint(Canvas canvas, Size size) {
    if (t == 0 || t >= 1) return;
    final radius = size.shortestSide;
    final center = size.center(Offset.zero);
    final paint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3;
    const colors = [Color(0xFFFFBB38), Color(0xFF28BD9B), Color(0xFFFF7959)];
    for (int i = 0; i < 18; i++) {
      final angle = i * math.pi / 9;
      final direction = Offset(math.cos(angle), math.sin(angle));
      final start =
          center +
          direction * radius * (.32 + .31 * Curves.easeOut.transform(t)) +
          Offset(0, t * t * 9);
      paint.color = colors[i % 3].withValues(alpha: 1 - t * t);
      canvas.drawLine(
        start,
        start + direction * (1 - t) * (i.isEven ? 14 : 8),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_Rays old) => old.t != t;
}

class _Glint extends CustomPainter {
  const _Glint(this.t);
  final double t;
  @override
  void paint(Canvas canvas, Size size) {
    final u = (t - .38) / .54;
    if (u <= 0 || u >= 1) return;
    final x = size.width * (u * 1.5 - .25);
    final rect = Rect.fromLTWH(
      x - size.width * .20,
      0,
      size.width * .40,
      size.height,
    );
    canvas.save();
    canvas.clipRRect(
      RRect.fromRectAndRadius(
        Offset.zero & size,
        Radius.circular(size.height * .45),
      ),
    );
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment(-1, -.28),
          end: Alignment(1, .28),
          colors: [Colors.transparent, Color(0x55ffffff), Colors.transparent],
        ).createShader(rect),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Glint old) => old.t != t;
}
