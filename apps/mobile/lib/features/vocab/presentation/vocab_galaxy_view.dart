import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'vocab_galaxy_layout.dart';

/// Interactive Word-Atlas-style star map (CustomPainter + pan/zoom).
///
/// Idle / invisible: no continuous pulse (0 FPS). Parent should pass
/// [visible]=false when the hub tab is not 图谱; this view also pauses when
/// the app lifecycle is not [AppLifecycleState.resumed].
class VocabGalaxyView extends StatefulWidget {
  const VocabGalaxyView({
    required this.layout,
    required this.states,
    required this.litCount,
    required this.onTapWord,
    this.visible = true,
    super.key,
  });

  final VocabGalaxyLayout layout;
  final List<VocabStarState> states;
  final int litCount;
  final ValueChanged<String> onTapWord;

  /// Hub tab / sheet visibility. False → stop tickers and skip paint work.
  final bool visible;

  @override
  State<VocabGalaxyView> createState() => _VocabGalaxyViewState();
}

class _VocabGalaxyViewState extends State<VocabGalaxyView>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  double _scale = 1.35;
  double _baseScale = 1.35;
  Offset _pan = Offset.zero;
  double _yaw = 0.55;
  late final AnimationController _pulse;
  int? _hover;
  AppLifecycleState _lifecycle = AppLifecycleState.resumed;

  bool get _active =>
      widget.visible && _lifecycle == AppLifecycleState.resumed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Short one-shot only for light-up; never `_pulse.repeat()` while idle
    // (slow.md: 星图静止 / 后台 → 0 帧).
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final bool wasActive = _active;
    _lifecycle = state;
    _syncAnimation();
    if (wasActive != _active && mounted) {
      setState(() {});
    }
  }

  @override
  void didUpdateWidget(covariant VocabGalaxyView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.visible != widget.visible) {
      _syncAnimation();
    }
    if (_active &&
        widget.litCount > oldWidget.litCount &&
        !_pulse.isAnimating) {
      _pulse.forward(from: 0);
    }
  }

  void _syncAnimation() {
    if (_active) return;
    if (_pulse.isAnimating) {
      _pulse.stop();
    }
    if (_pulse.value != 0) {
      _pulse.value = 0;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pulse.dispose();
    super.dispose();
  }

  void _reset() {
    setState(() {
      _scale = 1.35;
      _pan = Offset.zero;
      _yaw = 0.55;
    });
  }

  int? _hitTest(Offset local, Size size) {
    final List<VocabGalaxyStar> stars = widget.layout.stars;
    int? best;
    double bestScore = 22;
    for (int i = 0; i < stars.length; i++) {
      final VocabGalaxyStar s = stars[i];
      final Offset p = projectGalaxyPoint(
        x: s.x,
        y: s.y,
        z: s.z,
        size: size,
        scale: _scale,
        pan: _pan,
        yaw: _yaw,
      );
      final double d = (p - local).distance;
      final int st = i < widget.states.length ? widget.states[i] : 0;
      final double score = d - st * 3;
      if (score < bestScore) {
        bestScore = score;
        best = i;
      }
    }
    return best;
  }

  @override
  Widget build(BuildContext context) {
    return TickerMode(
      enabled: _active,
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final double w = constraints.maxWidth;
          final double h = constraints.maxHeight;
          if (!w.isFinite || !h.isFinite || w <= 0 || h <= 0) {
            return const SizedBox.expand();
          }
          final Size size = Size(w, h);
          // When hub tab / lifecycle inactive: keep a cheap placeholder so
          // IndexedStack can retain the State without continuous CustomPaint.
          if (!_active) {
            return const ColoredBox(color: Color(0xFF070A14));
          }
          return Stack(
            children: <Widget>[
              Positioned.fill(
                child: AnimatedBuilder(
                  animation: _pulse,
                  builder: (BuildContext context, _) {
                    return GestureDetector(
                      onScaleStart: (ScaleStartDetails d) {
                        _baseScale = _scale;
                      },
                      onScaleUpdate: (ScaleUpdateDetails d) {
                        setState(() {
                          _scale = (_baseScale * d.scale).clamp(0.55, 4.2);
                          _pan += d.focalPointDelta;
                          if (d.pointerCount >= 2) {
                            _yaw += d.rotation * 0.35;
                          }
                        });
                      },
                      onTapUp: (TapUpDetails d) {
                        final int? i = _hitTest(d.localPosition, size);
                        setState(() => _hover = i);
                        if (i != null) {
                          widget.onTapWord(widget.layout.stars[i].word);
                        }
                      },
                      onDoubleTap: _reset,
                      child: CustomPaint(
                        size: size,
                        painter: _GalaxyPainter(
                          layout: widget.layout,
                          states: widget.states,
                          scale: _scale,
                          pan: _pan,
                          yaw: _yaw,
                          time: _pulse.value * math.pi * 2,
                          hover: _hover,
                        ),
                      ),
                    );
                  },
                ),
              ),
              Positioned(
                left: 14,
                top: 12,
                child: _HudChip(
                  child: Text(
                    '${widget.litCount} / ${widget.layout.n} 词已点亮',
                    style: const TextStyle(
                      color: Color(0xFFE8ECF8),
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                    ),
                  ),
                ),
              ),
              const Positioned(
                left: 14,
                top: 44,
                child: _HudChip(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      _MiniDot(Color(0xFF6B7288), '未学'),
                      SizedBox(width: 10),
                      _MiniDot(Color(0xFFF2C46D), '在学'),
                      SizedBox(width: 10),
                      _MiniDot(Color(0xFFF5F7FF), '已掌握'),
                    ],
                  ),
                ),
              ),
              Positioned(
                right: 10,
                top: 12,
                child: Column(
                  children: <Widget>[
                    _ZoomBtn(
                      icon: Icons.add,
                      onTap: () => setState(
                        () => _scale = (_scale * 1.18).clamp(0.55, 4.2),
                      ),
                    ),
                    const SizedBox(height: 8),
                    _ZoomBtn(
                      icon: Icons.remove,
                      onTap: () => setState(
                        () => _scale = (_scale / 1.18).clamp(0.55, 4.2),
                      ),
                    ),
                    const SizedBox(height: 8),
                    _ZoomBtn(icon: Icons.refresh_rounded, onTap: _reset),
                  ],
                ),
              ),
              Positioned(
                left: 16,
                right: 16,
                bottom: 10,
                child: Text(
                  '双指缩放 · 拖动平移 · 点击星星打开单词',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: const Color(0xFF9AA3B8).withValues(alpha: 0.9),
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _HudChip extends StatelessWidget {
  const _HudChip({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: const Color(0xCC12162A),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0x33FFFFFF)),
      ),
      child: child,
    );
  }
}

class _MiniDot extends StatelessWidget {
  const _MiniDot(this.color, this.label);

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: const TextStyle(
            color: Color(0xFFC9D0E3),
            fontSize: 10,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _ZoomBtn extends StatelessWidget {
  const _ZoomBtn({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xCC12162A),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 36,
          height: 36,
          child: Icon(icon, size: 18, color: const Color(0xFFE8ECF8)),
        ),
      ),
    );
  }
}

class _GalaxyPainter extends CustomPainter {
  _GalaxyPainter({
    required this.layout,
    required this.states,
    required this.scale,
    required this.pan,
    required this.yaw,
    required this.time,
    required this.hover,
  });

  final VocabGalaxyLayout layout;
  final List<VocabStarState> states;
  final double scale;
  final Offset pan;
  final double yaw;
  final double time;
  final int? hover;

  @override
  void paint(Canvas canvas, Size size) {
    _paintNebula(canvas, size);
    final List<VocabGalaxyStar> stars = layout.stars;
    final List<int> order = List<int>.generate(stars.length, (int i) => i);
    order.sort((int a, int b) {
      final int sa = a < states.length ? states[a] : 0;
      final int sb = b < states.length ? states[b] : 0;
      return sa.compareTo(sb);
    });

    for (final int i in order) {
      final VocabGalaxyStar s = stars[i];
      final Offset p = projectGalaxyPoint(
        x: s.x,
        y: s.y,
        z: s.z,
        size: size,
        scale: scale,
        pan: pan,
        yaw: yaw,
      );
      if (p.dx < -20 ||
          p.dy < -20 ||
          p.dx > size.width + 20 ||
          p.dy > size.height + 20) {
        continue;
      }
      final int st = i < states.length ? states[i] : 0;
      final bool isHover = hover == i;
      double radius = 1.1 + s.seed * 0.9;
      Color color = Color.lerp(s.color, const Color(0xFFCCD0FF), 0.28)!;
      double alpha = 0.55;
      if (st >= 1) {
        radius = 2.4;
        alpha = 0.95;
        color = Color.lerp(s.color, const Color(0xFFFFD980), 0.35)!;
      }
      if (st >= 2) {
        radius = 3.2;
        alpha = 1;
        color = Color.lerp(s.color, const Color(0xFFF7F8FF), 0.55)!;
      }
      if (st >= 3) {
        radius = 4.2;
        color = const Color(0xFFFFBD57);
      }
      if (isHover) {
        radius *= 2.1;
        color = Colors.white;
        alpha = 1;
      }
      // Twinkle only while a light-up pulse is running (time==0 → static).
      final double twinkle = time == 0
          ? 1.0
          : 0.75 + 0.25 * math.sin(time * (1 + s.seed * 2.5) + s.seed * 50);
      if (st == 0) {
        alpha *= twinkle;
      }

      if (st >= 2 || isHover) {
        canvas.drawCircle(
          p,
          radius * 2.8,
          Paint()
            ..color = color.withValues(alpha: 0.18 * alpha)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
        );
      }
      canvas.drawCircle(
        p,
        radius,
        Paint()..color = color.withValues(alpha: alpha),
      );
    }

    // Topic labels on arm midpoints.
    final TextPainter tp = TextPainter(
      textDirection: TextDirection.ltr,
      maxLines: 1,
    );
    for (int t = 0; t < layout.topics.length; t++) {
      final Offset c = layout.topicCenters[t];
      final Offset p = projectGalaxyPoint(
        x: c.dx,
        y: 0,
        z: c.dy,
        size: size,
        scale: scale,
        pan: pan,
        yaw: yaw,
      );
      if (p.dx < 8 ||
          p.dy < 8 ||
          p.dx > size.width - 8 ||
          p.dy > size.height - 28) {
        continue;
      }
      final Color col =
          kVocabGalaxyTopicColors[t % kVocabGalaxyTopicColors.length];
      tp.text = TextSpan(
        text: vocabGalaxyTopicLabel(layout.topics[t]),
        style: TextStyle(
          color: col.withValues(alpha: 0.92),
          fontSize: 12,
          fontWeight: FontWeight.w800,
          shadows: const <Shadow>[
            Shadow(color: Color(0xCC000000), blurRadius: 6),
          ],
        ),
      );
      tp.layout();
      tp.paint(canvas, p - Offset(tp.width / 2, tp.height / 2));
    }
  }

  void _paintNebula(Canvas canvas, Size size) {
    final Rect rect = Offset.zero & size;
    final ui.Gradient bg = ui.Gradient.radial(
      Offset(size.width * 0.5, size.height * 0.52),
      size.shortestSide * 0.72,
      const <Color>[
        Color(0xFF3A2418),
        Color(0xFF1A1438),
        Color(0xFF0B1024),
        Color(0xFF070A14),
      ],
      const <double>[0.0, 0.28, 0.62, 1.0],
    );
    canvas.drawRect(rect, Paint()..shader = bg);

    canvas.drawCircle(
      Offset(size.width * 0.35, size.height * 0.42),
      size.shortestSide * 0.34,
      Paint()
        ..color = const Color(0x443A2868)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 48),
    );
    canvas.drawCircle(
      Offset(size.width * 0.62, size.height * 0.58),
      size.shortestSide * 0.28,
      Paint()
        ..color = const Color(0x33204A5C)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 42),
    );
    canvas.drawCircle(
      Offset(size.width * 0.5, size.height * 0.52),
      size.shortestSide * 0.12,
      Paint()
        ..color = const Color(0x55C47A3A)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 28),
    );
  }

  @override
  bool shouldRepaint(covariant _GalaxyPainter oldDelegate) {
    return oldDelegate.scale != scale ||
        oldDelegate.pan != pan ||
        oldDelegate.yaw != yaw ||
        oldDelegate.time != time ||
        oldDelegate.hover != hover ||
        oldDelegate.layout != layout ||
        oldDelegate.states != states;
  }
}
