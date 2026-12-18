import 'package:flutter/material.dart';

extension ArcadeTheme on BuildContext {
  ArcadePalette get arcade =>
      ArcadePalette(Theme.of(this).brightness == Brightness.dark);
}

class ArcadePalette {
  const ArcadePalette(this.dark);
  final bool dark;
  Color get night => dark ? const Color(0xff15171d) : const Color(0xfff5f7f9);
  Color get panel => dark ? const Color(0xff22252e) : const Color(0xffffffff);
  Color get tile => dark ? const Color(0xff211b32) : const Color(0xfff1edfc);
  Color get edge => dark ? const Color(0xff343845) : const Color(0xffd5d8e0);
  Color get snow => dark ? const Color(0xfff7f4ff) : const Color(0xff172334);
  Color get mist => dark ? const Color(0xffbcb3d1) : const Color(0xff506075);
  Color get coral => dark ? const Color(0xfff5715f) : const Color(0xffc33e31);
  Color get mint => dark ? const Color(0xff7adba7) : const Color(0xff16744e);
}
