import 'package:flutter/material.dart';

/// Face grids fit a circle. A gesturing teacher needs the lower corners for
/// elbows and the upper corners for raised hands. Both use the same footprint.
class CoachPortraitFrame extends StatelessWidget {
  const CoachPortraitFrame({
    super.key,
    required this.fullBody,
    required this.child,
    this.frame = const BoxDecoration(),
    this.inset = 0,
    this.faceColor,
  });

  final bool fullBody;
  final Widget child;
  final BoxDecoration frame;
  final double inset;
  final Color? faceColor;

  static const LinearGradient _daylight = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: <Color>[Color(0xfffffaf0), Color(0xffe6f7ff), Color(0xffc6e9e6)],
  );
  static const LinearGradient _evening = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: <Color>[Color(0xff486476), Color(0xff30475e), Color(0xff1e3c49)],
  );

  @override
  Widget build(BuildContext context) {
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints box) {
        final double radius = box.biggest.shortestSide * .14;
        final double edge =
            inset + (frame.border?.dimensions.horizontal ?? 0) / 2;
        return Container(
          padding: EdgeInsets.all(inset),
          decoration: frame.copyWith(
            shape: fullBody ? BoxShape.rectangle : BoxShape.circle,
            borderRadius: fullBody ? BorderRadius.circular(radius) : null,
          ),
          child: fullBody
              ? ClipRRect(
                  borderRadius: BorderRadius.circular(
                    (radius - edge).clamp(0.0, radius),
                  ),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: dark ? _evening : _daylight,
                    ),
                    child: child,
                  ),
                )
              : ClipOval(
                  child: faceColor == null
                      ? child
                      : ColoredBox(color: faceColor!, child: child),
                ),
        );
      },
    );
  }
}
