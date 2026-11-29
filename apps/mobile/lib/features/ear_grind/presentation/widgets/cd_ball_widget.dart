import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../ear_polish_theme.dart';

enum CdBallPlaybackState { idle, playing, paused }

/// 72×72 磨耳朵 CD 悬浮球：静止 / 旋转+进度环 / 暂停条。
class CdBallWidget extends StatefulWidget {
  const CdBallWidget({
    super.key,
    required this.state,
    this.progress = 0,
    this.size = 72,
    this.onTap,
  });

  final CdBallPlaybackState state;
  final double progress;
  final double size;
  final VoidCallback? onTap;

  @override
  State<CdBallWidget> createState() => _CdBallWidgetState();
}

class _CdBallWidgetState extends State<CdBallWidget>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spin;

  @override
  void initState() {
    super.initState();
    _spin = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 4),
    );
    _syncSpin();
  }

  @override
  void didUpdateWidget(covariant CdBallWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state != widget.state) _syncSpin();
  }

  void _syncSpin() {
    if (widget.state == CdBallPlaybackState.playing) {
      if (!_spin.isAnimating) _spin.repeat();
    } else {
      _spin.stop();
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final double p = widget.progress.clamp(0.0, 1.0);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: widget.onTap,
        customBorder: const CircleBorder(),
        child: SizedBox(
          width: widget.size,
          height: widget.size,
          child: Stack(
            alignment: Alignment.center,
            children: <Widget>[
              CustomPaint(
                size: Size.square(widget.size),
                painter: _ProgressRingPainter(
                  progress: p,
                  active: widget.state != CdBallPlaybackState.idle,
                ),
              ),
              AnimatedBuilder(
                animation: _spin,
                builder: (BuildContext context, Widget? child) {
                  return Transform.rotate(
                    angle: widget.state == CdBallPlaybackState.playing
                        ? _spin.value * math.pi * 2
                        : 0,
                    child: child,
                  );
                },
                child: _DiscFace(size: widget.size * 0.72),
              ),
              if (widget.state == CdBallPlaybackState.paused)
                Icon(
                  Icons.pause_rounded,
                  size: widget.size * 0.28,
                  color: EarPolishTheme.textPrimary,
                ),
              if (widget.state == CdBallPlaybackState.playing)
                CustomPaint(
                  size: Size.square(widget.size),
                  painter: _ProgressDotPainter(progress: p),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DiscFace extends StatelessWidget {
  const _DiscFace({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const SweepGradient(
          colors: <Color>[
            Color(0xFFE8EBEF),
            Color(0xFF9AA3B0),
            Color(0xFFE4E8EE),
            Color(0xFF7E8794),
            Color(0xFFE8EBEF),
          ],
        ),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.45),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Center(
        child: Container(
          width: size * 0.28,
          height: size * 0.28,
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            color: EarPolishTheme.discCenter,
          ),
          child: Center(
            child: Container(
              width: size * 0.1,
              height: size * 0.1,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: Color(0xFF121417),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ProgressRingPainter extends CustomPainter {
  _ProgressRingPainter({required this.progress, required this.active});

  final double progress;
  final bool active;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset c = size.center(Offset.zero);
    final double radius = size.shortestSide / 2 - 3;
    final Paint track = Paint()
      ..color = const Color(0xFF2A2F38)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(c, radius, track);
    if (!active || progress <= 0) return;
    final Paint arc = Paint()
      ..shader = SweepGradient(
        startAngle: -math.pi / 2,
        colors: const <Color>[
          EarPolishTheme.limeMuted,
          EarPolishTheme.lime,
        ],
        stops: const <double>[0, 1],
        transform: const GradientRotation(-math.pi / 2),
      ).createShader(Rect.fromCircle(center: c, radius: radius))
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      Rect.fromCircle(center: c, radius: radius),
      -math.pi / 2,
      progress * math.pi * 2,
      false,
      arc,
    );
  }

  @override
  bool shouldRepaint(covariant _ProgressRingPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.active != active;
}

class _ProgressDotPainter extends CustomPainter {
  _ProgressDotPainter({required this.progress});

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset c = size.center(Offset.zero);
    final double radius = size.shortestSide / 2 - 3;
    final double angle = -math.pi / 2 + progress * math.pi * 2;
    final Offset dot = Offset(
      c.dx + radius * math.cos(angle),
      c.dy + radius * math.sin(angle),
    );
    canvas.drawCircle(dot, 4.5, Paint()..color = EarPolishTheme.lime);
  }

  @override
  bool shouldRepaint(covariant _ProgressDotPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
