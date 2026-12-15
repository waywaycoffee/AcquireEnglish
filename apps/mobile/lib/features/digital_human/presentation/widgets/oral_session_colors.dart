import 'package:flutter/material.dart';

/// Colors shared by the lesson, free chat and in-player practice panels.
class OralSessionColors {
  const OralSessionColors._(this.dark);

  factory OralSessionColors.of(BuildContext context) =>
      OralSessionColors._(Theme.of(context).brightness == Brightness.dark);

  final bool dark;
  static const Color primary = Color(0xFF087F73);

  Color get sky => dark ? const Color(0xFF14293C) : const Color(0xFFD8F5FF);
  Color get canvas => dark ? const Color(0xFF10232D) : const Color(0xFFF1F8F7);
  Color get surface => dark ? const Color(0xFF1B3540) : Colors.white;
  Color get ink => dark ? const Color(0xFFEAF9F8) : const Color(0xFF163D42);
  Color get subtle => dark ? const Color(0xFFAEC9CC) : const Color(0xFF4C6A70);
  Color get accent => dark ? const Color(0xFF78E0CD) : const Color(0xFF076E65);
  Color get tint => dark ? const Color(0xFF214B50) : const Color(0xFFDDF5EE);
  Color get line => dark ? const Color(0xFF31505B) : const Color(0xFFD6E8E6);
  Color get error => dark ? const Color(0xFFFFB5A6) : const Color(0xFFAA343D);
}
