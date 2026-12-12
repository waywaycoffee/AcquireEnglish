import 'dart:async';

/// One visual reminder per round. Opening/TTS/recording never count as silence.
class SilentIdleReminder {
  SilentIdleReminder({
    required this.isActive,
    required this.canRemind,
    required this.onReminder,
    this.delay = const Duration(seconds: 18),
  });

  final bool Function() isActive;
  final bool Function() canRemind;
  final void Function() onReminder;
  final Duration delay;
  Timer? _timer;
  bool _shown = false;

  void reset() {
    cancel();
    _shown = false;
  }

  void cancel() => _timer?.cancel();

  void schedule() {
    cancel();
    if (_shown || !isActive()) return;
    _timer = Timer(delay, () {
      if (!isActive()) return;
      if (!canRemind()) {
        schedule();
        return;
      }
      _shown = true;
      onReminder();
    });
  }
}
