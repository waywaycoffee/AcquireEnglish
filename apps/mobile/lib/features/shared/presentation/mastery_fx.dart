import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../audio/success_sfx.dart';

/// Anchored to the root overlay so advancing a card cannot cut off the effect.
void showMasteryFx(BuildContext context, {bool mistake = false}) {
  final OverlayState? overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  final bool reduced = MediaQuery.disableAnimationsOf(context);
  unawaited(SuccessSfx.instance.play(SuccessSfxKind.reward));
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => IgnorePointer(
      child: Center(
        child: TweenAnimationBuilder<double>(
          duration: const Duration(milliseconds: 900),
          tween: Tween<double>(begin: 0, end: 1),
          onEnd: () {
            entry.remove();
            entry.dispose();
          },
          builder: (_, double t, Widget? label) => Opacity(
            opacity: reduced ? 1 : ((1 - t) * 4).clamp(0.0, 1.0),
            child: CustomPaint(
              foregroundPainter: reduced ? null : _Cut(t),
              child: Padding(
                padding: const EdgeInsets.all(48),
                child: Transform.scale(
                  scale: reduced
                      ? 1
                      : .85 +
                            .15 *
                                Curves.easeOutBack.transform(
                                  math.min(1, t * 3),
                                ),
                  child: label,
                ),
              ),
            ),
          ),
          child: Material(
            elevation: 6,
            color: const Color(0xff095951),
            borderRadius: BorderRadius.circular(28),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 13),
              child: Text(
                mistake ? '✓  斩掉错题' : '✓  已斩 · 掌握了',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: 19,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  overlay.insert(entry);
}

class _Cut extends CustomPainter {
  const _Cut(this.t);
  final double t;
  @override
  void paint(Canvas canvas, Size size) {
    final Offset c = size.center(Offset.zero);
    final Paint paint = Paint()..strokeCap = StrokeCap.round;
    final double k = Curves.easeOut.transform(math.min(1, t * 3));
    final Offset v = Offset(size.width * .47, -size.height * .36);
    final Offset end = c + v * (2 * k - 1);
    final Offset start = c + v * (2 * (t * 3 - .33).clamp(0.0, 1.0) - 1);
    paint
      ..color = const Color(0xff66fbd2)
      ..strokeWidth = 7;
    canvas.drawLine(start, end, paint);
    paint
      ..color = Colors.white
      ..strokeWidth = 2;
    canvas.drawLine(start, end, paint);
    if (t < .1) return;
    final double burst = Curves.easeOut.transform((t - .1) / .9);
    for (int i = 0; i < 16; i++) {
      final Offset dir = Offset.fromDirection(i * math.pi / 8);
      paint
        ..strokeWidth = 3
        ..color = i.isEven ? const Color(0xffffbd41) : const Color(0xff16b598);
      final Offset p =
          c +
          Offset(dir.dx * size.width * .35, dir.dy * 36) +
          dir * (burst * 36);
      canvas.drawLine(p, p + dir * (12 * (1 - burst)), paint);
    }
  }

  @override
  bool shouldRepaint(_Cut oldDelegate) => oldDelegate.t != t;
}
