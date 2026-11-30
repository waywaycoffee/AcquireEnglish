/// Sentence TTS queue: enqueue speakable chunks, prefetch next, clear on abort.
///
/// Mirrors `services/api/app/services/tutor_curriculum/tts_queue.py`.
class TutorTtsQueue {
  TutorTtsQueue({this.onPrefetch});

  final void Function(String next)? onPrefetch;

  final List<String> _items = <String>[];
  bool _aborted = false;

  int get length => _items.length;

  bool get isEmpty => _items.isEmpty;

  void enqueue(String sentence) {
    final String text = sentence.trim();
    if (text.isEmpty || _aborted) return;
    _items.add(text);
    if (_items.length > 1) {
      onPrefetch?.call(_items[1]);
    }
  }

  String? pop() {
    if (_items.isEmpty) return null;
    return _items.removeAt(0);
  }

  String? peek() => _items.isEmpty ? null : _items.first;

  /// Clear pending sentences and reject further enqueue until [reset].
  void clear() {
    _items.clear();
    _aborted = true;
  }

  void reset() {
    _items.clear();
    _aborted = false;
  }
}
