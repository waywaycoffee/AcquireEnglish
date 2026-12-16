import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../audio/reward_preferences.dart';

/// Short, local celebration. The medal bitmap stays cached during the burst.
class PrizeBurst extends StatelessWidget {
  const PrizeBurst({required this.child, super.key});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context) || RewardPreferences.reduced)
      return child;
    return TweenAnimationBuilder<double>(
      duration: const Duration(milliseconds: 880),
      tween: Tween(begin: 0.0, end: 1.0),
      child: RepaintBoundary(child: child),
      builder: (context, t, art) {
        final k = Curves.easeOutBack.transform((t / .65).clamp(0.0, 1.0));
        return RepaintBoundary(
          child: CustomPaint(
            painter: _Rays(t),
            child: Transform.scale(scale: .55 + .45 * k, child: art),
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
