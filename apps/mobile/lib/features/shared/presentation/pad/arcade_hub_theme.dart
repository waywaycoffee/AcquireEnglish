import 'package:flutter/material.dart';

extension ArcadeTheme on BuildContext {
  ArcadePalette get arcade =>
      ArcadePalette(Theme.of(this).brightness == Brightness.dark);
}

class ArcadePalette {
  const ArcadePalette(this.dark);
  final bool dark;
  Color get night => dark ? const Color(0xff19151f) : const Color(0xfff5f3ff);
  Color get panel => dark ? const Color(0xff0c0912) : const Color(0xffffffff);
  Color get tile => dark ? const Color(0xff211b32) : const Color(0xfff1edfc);
  Color get edge => dark ? const Color(0xff403456) : const Color(0xffd8cfea);
  Color get snow => dark ? const Color(0xfff7f4ff) : const Color(0xff241e38);
  Color get mist => dark ? const Color(0xffbcb3d1) : const Color(0xff625a77);
  Color get coral => dark ? const Color(0xfff5715f) : const Color(0xffc33e31);
  Color get mint => dark ? const Color(0xff7adba7) : const Color(0xff16744e);
}

class ArcadeSky extends CustomPainter {
  const ArcadeSky(this.dark);
  final bool dark;
  @override
  void paint(Canvas canvas, Size size) {
    final Rect bounds = Offset.zero & size;
    canvas.drawRect(
      bounds,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: dark
              ? const <Color>[
                  Color(0xff131019),
                  Color(0xff211e29),
                  Color(0xff301c24),
                ]
              : const <Color>[
                  Color(0xfff4f0ff),
                  Color(0xfff9f7ff),
                  Color(0xffffede5),
                ],
        ).createShader(bounds),
    );
    final Paint dot = Paint()
      ..color = dark ? const Color(0x0effebdb) : const Color(0x187047b7);
    for (double y = 10; y < size.height; y += 20) {
      for (double x = 10; x < size.width; x += 20) {
        canvas.drawCircle(Offset(x, y), 1.2, dot);
      }
    }
  }

  @override
  bool shouldRepaint(ArcadeSky oldDelegate) => dark != oldDelegate.dark;
}
