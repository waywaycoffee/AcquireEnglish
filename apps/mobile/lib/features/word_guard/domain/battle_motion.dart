import 'dart:math';

/// Retain fractional time across vsyncs, but never replay a long app stall.
class BattleClock {
  static const double step = 1 / 30;
  double remainder = 0;

  double advance(double seconds) {
    remainder += seconds.clamp(0.0, .05);
    final int ticks = ((remainder + 1e-9) / step).floor();
    final double elapsed = ticks * step;
    remainder = max(0, remainder - elapsed);
    return elapsed;
  }
}

double battleRecoil(double seconds) {
  if (seconds < 0 || seconds >= .22) return 0;
  final double u = seconds / .22;
  return sin(u * pi * 1.6) * (1 - u) * (1 - u);
}

/// The entry margin includes space for the wordplate. Keep travel duration
/// independent of lane height and use this coordinate for both paint and hits.
double laneY(double progress, double height, {required bool boss}) {
  final double start = min(.48, (boss ? 157 : 121) / max(1.0, height));
  return start + (1 - start) * ((progress + .08) / 1.08).clamp(0.0, 1.0);
}
