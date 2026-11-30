import 'dart:async';

/// Sentence TTS queue: enqueue speakable chunks, drain sequentially, clear on abort.
///
/// Mirrors `services/api/app/services/tutor_curriculum/tts_queue.py`.
class TutorTtsQueue {
  TutorTtsQueue({
    required this.speak,
    this.stop,
    this.onSpeaking,
    this.onPrefetch,
  });

  /// Speak one sentence and complete when audio finishes.
  final Future<void> Function(String text) speak;

  /// Stop any in-flight utterance (optional).
  final Future<void> Function()? stop;

  /// Fired when a sentence begins speaking (for live subtitle sync).
  final void Function(String text)? onSpeaking;

  final void Function(String next)? onPrefetch;

  final List<String> _items = <String>[];
  bool _aborted = false;
  bool _draining = false;
  int _generation = 0;

  int get length => _items.length;

  bool get isEmpty => _items.isEmpty;

  bool get isSpeaking => _draining;

  void enqueue(String sentence) {
    final String text = sentence.trim();
    if (text.isEmpty || _aborted) return;
    _items.add(text);
    if (_items.length > 1) {
      onPrefetch?.call(_items[1]);
    }
    unawaited(_drain());
  }

  String? peek() => _items.isEmpty ? null : _items.first;

  /// Clear pending sentences, stop TTS, and reject further enqueue until [reset].
  Future<void> clear() async {
    _generation++;
    _items.clear();
    _aborted = true;
    _draining = false;
    try {
      await stop?.call();
    } catch (_) {}
  }

  void reset() {
    _generation++;
    _items.clear();
    _aborted = false;
    _draining = false;
  }

  Future<void> _drain() async {
    if (_draining || _aborted) return;
    _draining = true;
    final int gen = _generation;
    try {
      while (!_aborted && gen == _generation && _items.isNotEmpty) {
        final String text = _items.removeAt(0);
        if (_items.isNotEmpty) {
          onPrefetch?.call(_items.first);
        }
        onSpeaking?.call(text);
        try {
          await speak(text);
        } catch (_) {
          // Keep draining remaining sentences; OEM TTS can flake.
        }
        if (gen != _generation || _aborted) break;
      }
    } finally {
      if (gen == _generation) {
        _draining = false;
      }
    }
  }
}
