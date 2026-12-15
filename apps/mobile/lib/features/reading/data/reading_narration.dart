import 'reading_continuous_tts.dart';

/// Retry a missing clip using the selected narrator, then resume the book.
/// Attach error handlers immediately, even for speculative requests.
class ReadingNarration {

  Future<void> page({
    required List<ReadingSpeakUnit> units,
    required bool Function() active,
    required Future<String> Function(ReadingSpeakUnit) resolve,
    required Future<void> Function(String, ReadingSpeakUnit) play,
    required Future<String> Function(ReadingSpeakUnit) synthesize,
    required void Function(int) onUnit,
    /// 云端音色找不到也不再中断：用设备语音把这一句读完，继续下一页。
    Future<void> Function(ReadingSpeakUnit)? fallback,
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
      final url = await (pending ?? lookup(unit));
      if (!active()) return;
      pending = i + 1 < units.length ? lookup(units[i + 1]) : null;
      if (url.isNotEmpty) {
        try {
          await play(url, unit);
          continue;
        } catch (_) {
          if (!active()) return;
        }
      }
      String generated;
      try {
        generated = await synthesize(unit);
      } catch (_) {
        if (!active()) return;
        if (fallback == null) rethrow;
        await fallback(unit);
        continue;
      }
      if (!active()) return;
      try {
        await play(generated, unit);
      } catch (_) {
        if (!active()) return;
        if (fallback == null) rethrow;
        await fallback(unit);
      }
    }
  }
}
