import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'navigation_destination.dart';

/// SharedPreferences key: whether the main left sidebar/rail is hidden.
const String kSidebarCollapsedPrefsKey = 'shell_sidebar_collapsed_v1';

/// `true` = sidebar hidden, content uses full width. Persisted across launches.
class SidebarCollapsedNotifier extends Notifier<bool> {
  bool _dirty = false;

  /// Destination that already received one auto-collapse for this visit.
  /// Remounting another [PadScaffold] for the same module must not hide the
  /// rail again after the user pressed back to reveal it.
  AppNavDestination? _autoCollapsedFor;

  @override
  bool build() {
    Future<void>.microtask(_load);
    return false;
  }

  Future<void> _load() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final bool saved = prefs.getBool(kSidebarCollapsedPrefsKey) ?? false;
      // Do not clobber an in-session setCollapsed (auto-collapse / toggle).
      if (!_dirty && saved != state) {
        state = saved;
      }
    } catch (_) {}
  }

  Future<void> setCollapsed(bool value) async {
    _dirty = true;
    if (state == value) {
      // Still persist when auto-collapse repeats the same value after hydrate.
      try {
        final SharedPreferences prefs = await SharedPreferences.getInstance();
        await prefs.setBool(kSidebarCollapsedPrefsKey, value);
      } catch (_) {}
      return;
    }
    state = value;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setBool(kSidebarCollapsedPrefsKey, value);
    } catch (_) {}
  }

  Future<void> toggle() => setCollapsed(!state);

  /// Expand the main left rail and keep it open across remounts of the same
  /// module (e.g. nested PadScaffold after pressing back).
  Future<void> reveal() async {
    _dirty = true;
    await setCollapsed(false);
  }

  /// Call when a [PadScaffold] mounts/updates. Clears the one-shot auto-collapse
  /// marker when the active module changes so the next module can hide the rail.
  void noteDestination(AppNavDestination destination, {required bool autoCollapse}) {
    if (!autoCollapse) {
      _autoCollapsedFor = null;
      return;
    }
    if (_autoCollapsedFor != null && _autoCollapsedFor != destination) {
      _autoCollapsedFor = null;
    }
  }

  /// Hide the rail once per destination visit (not on every PadScaffold remount).
  Future<void> ensureAutoCollapsedFor(AppNavDestination destination) async {
    if (_autoCollapsedFor == destination) return;
    _autoCollapsedFor = destination;
    await setCollapsed(true);
  }
}

final NotifierProvider<SidebarCollapsedNotifier, bool>
sidebarCollapsedProvider = NotifierProvider<SidebarCollapsedNotifier, bool>(
  SidebarCollapsedNotifier.new,
);
