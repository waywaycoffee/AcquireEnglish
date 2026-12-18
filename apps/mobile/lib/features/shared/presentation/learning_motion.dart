import 'package:flutter/material.dart';

/// Durations describe meaning, not screen names. Never delay a learning write
/// or a route decision until the visual feedback has finished.
enum LearningMotion {
  press(90),
  feedback(180),
  lessonStep(200),
  phrase(210),
  routeIn(220),
  routeOut(180),
  card(235),
  expand(320),
  celebrate(640);

  const LearningMotion(this.ms);
  final int ms;
  Duration get duration => Duration(milliseconds: ms);

  Duration of(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : duration;
}

/// The incoming element rises. The outgoing copy fades and cannot
/// accept another tap while its successor is being displayed.
class LessonSwap extends StatelessWidget {
  const LessonSwap({
    super.key,
    required this.child,
    this.motion = LearningMotion.lessonStep,
  });

  final Widget child;
  final LearningMotion motion;

  static Widget _transition(Widget child, Animation<double> animation) {
    return FadeTransition(
      opacity: animation,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, .035),
          end: Offset.zero,
        ).animate(animation),
        child: child,
      ),
    );
  }

  static Widget _layout(Widget? current, List<Widget> previous) => Stack(
    alignment: Alignment.center,
    children: <Widget>[
      for (final Widget old in previous)
        ExcludeSemantics(child: IgnorePointer(child: old)),
      if (current != null) current,
    ],
  );

  @override
  Widget build(BuildContext context) {
    final Duration duration = motion.of(context);
    if (duration == Duration.zero) return child;
    return AnimatedSwitcher(
      duration: duration,
      reverseDuration: duration ~/ 2,
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeIn,
      layoutBuilder: _layout,
      transitionBuilder: _transition,
      child: child,
    );
  }
}

/// A cover or medal keeps its identity across both directions of a route.
class LearningHero extends StatelessWidget {
  const LearningHero({super.key, required this.tag, required this.child});
  final Object tag;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return Hero(
      tag: tag,
      transitionOnUserGestures: true,
      child: Material(type: MaterialType.transparency, child: child),
    );
  }
}
