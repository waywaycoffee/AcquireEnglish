import 'dart:async';

import 'package:media_kit/media_kit.dart';

/// Ensures only one study [Player] owns audible playback at a time.
///
/// Players stay in [_live] until [markDisposed] / [_forceStop] so a still-
/// disposing previous instance is force-stopped when the next [claim] or
/// [stopAll] runs. That closes the race where [release] cleared ownership
/// before native dispose finished and two videos played together.
class StudyPlaybackCoordinator {
  StudyPlaybackCoordinator._();

  static final Set<Player> _live = <Player>{};

  static void claim(Player player) {
    final List<Player> others = _live
        .where((Player p) => !identical(p, player))
        .toList(growable: false);
    _live.add(player);
    for (final Player previous in others) {
      unawaited(_forceStop(previous));
    }
  }

  /// Clears active ownership bookkeeping. The player stays tracked in [_live]
  /// until [markDisposed] so a concurrent [claim] can still force-stop it.
  static void release(Player player) {
    // Intentionally keep [player] in [_live] until disposed.
  }

  static void markDisposed(Player player) {
    _live.remove(player);
  }

  static Future<void> stopActive() => stopAll();

  /// Pause/stop/dispose every study player still tracked.
  static Future<void> stopAll() async {
    final List<Player> previous = _live.toList(growable: false);
    if (previous.isEmpty) return;
    await Future.wait(previous.map(_forceStop));
  }

  static Future<void> _forceStop(Player player) async {
    _live.remove(player);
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
