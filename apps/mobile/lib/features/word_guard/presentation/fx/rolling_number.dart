import 'package:flutter/material.dart';

/// 数字滚动：旧值滚到新值，末位轻微弹跳（260ms）。
class RollingNumber extends StatelessWidget {
  const RollingNumber({
    required this.value,
    this.style,
    this.duration = const Duration(milliseconds: 260),
    super.key,
  });

  final int value;
  final TextStyle? style;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: value.toDouble(), end: value.toDouble()),
      duration: duration,
      curve: Curves.easeOutCubic,
      builder: (BuildContext context, double shown, Widget? child) {
        return Text(shown.round().toString(), style: style);
      },
    );
  }
}

/// 从旧值过渡到新值的数字，用于任何数值变化。
class AnimatedCount extends StatefulWidget {
  const AnimatedCount({
    required this.value,
    this.style,
    this.duration = const Duration(milliseconds: 260),
    super.key,
  });

  final int value;
  final TextStyle? style;
  final Duration duration;

  @override
  State<AnimatedCount> createState() => _AnimatedCountState();
}

class _AnimatedCountState extends State<AnimatedCount> {
  late int _from = widget.value;

  @override
  void didUpdateWidget(AnimatedCount oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) {
      _from = oldWidget.value;
    }
  }

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: _from.toDouble(), end: widget.value.toDouble()),
      duration: widget.duration,
      curve: Curves.easeOutCubic,
      builder: (BuildContext context, double shown, Widget? child) {
        return Text(shown.round().toString(), style: widget.style);
      },
    );
  }
}