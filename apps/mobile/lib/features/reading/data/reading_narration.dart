import 'reading_continuous_tts.dart';

/// Retain the same local narrator after the first unavailable sentence.
/// Attach error handlers immediately, even for speculative requests.
class ReadingNarration {
  bool local = false;

  Future<void> page({
    required List<ReadingSpeakUnit> units,
    required bool Function() active,
    required Future<String> Function(ReadingSpeakUnit) resolve,
    required Future<void> Function(String, ReadingSpeakUnit) play,
    required Future<void> Function(ReadingSpeakUnit) device,
    required void Function(int) onUnit,
    required void Function() onFallback,
  }) async {
    Future<String> lookup(ReadingSpeakUnit unit) async {
      try {
        return await resolve(unit).timeout(const Duration(seconds: 4));
      } catch (_) {
        return '';
      }
    }

    Future<String>? pending;
    for (int i = 0; i < units.length && active(); i++) {
      final ReadingSpeakUnit unit = units[i];
      onUnit(i);
      if (!local) {
        final String url = await (pending ?? lookup(unit));
        if (!active()) return;
        if (url.isNotEmpty) {
          pending = i + 1 < units.length ? lookup(units[i + 1]) : null;
          try {
            await play(url, unit);
            continue;
          } catch (_) {
            if (!active()) return;
          }
        }
        local = true;
        onFallback();
      }
      if (active()) await device(unit);
    }
  }
}
