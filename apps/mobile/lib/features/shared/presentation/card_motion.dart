import 'package:flutter/material.dart';
import 'learning_motion.dart';

/// Animate the current card in place so a fast second tap cannot hit a stale answer.
class CardMotion extends StatefulWidget {
  const CardMotion({
    super.key,
    required this.identity,
    required this.child,
    this.revealed = false,
  });
  final Object identity;
  final bool revealed;
  final Widget child;
  @override
  State<CardMotion> createState() => _CardMotionState();
}

class _CardMotionState extends State<CardMotion>
    with SingleTickerProviderStateMixin {
  late final AnimationController _clock = AnimationController(
    vsync: this,
    duration: LearningMotion.card.duration,
  );
  bool _reveal = false;
  bool? _reduce;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bool reduce = MediaQuery.disableAnimationsOf(context);
    if (reduce) {
      _clock.value = 1;
    } else if (_reduce == null) {
      _clock.forward();
    }
    _reduce = reduce;
  }

  @override
  void didUpdateWidget(CardMotion oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.identity == widget.identity &&
        oldWidget.revealed == widget.revealed)
      return;
    _reveal = oldWidget.identity == widget.identity && widget.revealed;
    if (_reduce != true) _clock.forward(from: 0);
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _clock,
    child: RepaintBoundary(child: widget.child),
    builder: (BuildContext context, Widget? child) {
      final double t = Curves.easeOutCubic.transform(_clock.value);
      final double scale = _reveal
          ? .94 + .06 * Curves.easeOutBack.transform(_clock.value)
          : .98 + .02 * t;
      return Transform.translate(
        offset: Offset(
          _reveal ? 0 : 24 * (1 - t),
          (_reveal ? 12 : 4) * (1 - t),
        ),
        child: Transform.scale(
          scale: scale,
          alignment: Alignment.topCenter,
          child: Opacity(opacity: .55 + .45 * t, child: child),
        ),
      );
    },
  );
}
