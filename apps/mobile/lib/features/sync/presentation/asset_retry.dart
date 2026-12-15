import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// One retry per failed build. Riverpod cancels it when the session changes,
/// another refresh starts, or the container is disposed.
class AssetRetry {
  int _failures = 0;
  String _session = '';

  void start(String token) {
    if (_session != token) _failures = 0;
    _session = token;
  }

  void success() => _failures = 0;

  void schedule(Ref ref) {
    if (!ref.mounted) return;
    const delays = [15, 60, 300];
    final delay = delays[_failures.clamp(0, delays.length - 1)];
    _failures++;
    final timer = Timer(Duration(seconds: delay), () {
      if (ref.mounted) ref.invalidateSelf();
    });
    ref.onDispose(timer.cancel);
  }
}
