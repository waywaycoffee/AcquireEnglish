import 'dart:async';

import 'package:media_kit/media_kit.dart';

/// Ensures only one study [Player] owns audible playback at a time.
class StudyPlaybackCoordinator {
  StudyPlaybackCoordinator._();

  static Player? _active;

  static void claim(Player player) {
    final Player? previous = _active;
    _active = player;
    if (previous != null && !identical(previous, player)) {
      unawaited(_forceStop(previous));
    }
  }

  static void release(Player player) {
    if (identical(_active, player)) {
      _active = null;
    }
  }

  static Future<void> stopActive() async {
    final Player? previous = _active;
    _active = null;
    if (previous != null) {
      await _forceStop(previous);
    }
  }

  static Future<void> _forceStop(Player player) async {
    try {
      await player.pause();
    } catch (_) {}
    try {
      await player.stop();
    } catch (_) {}
    try {
      await player.dispose();
    } catch (_) {}
  }
}
