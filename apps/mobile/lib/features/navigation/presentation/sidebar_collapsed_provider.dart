import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// SharedPreferences key: whether the main left sidebar/rail is hidden.
const String kSidebarCollapsedPrefsKey = 'shell_sidebar_collapsed_v1';

/// `true` = sidebar hidden, content uses full width. Persisted across launches.
class SidebarCollapsedNotifier extends Notifier<bool> {
  bool _dirty = false;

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
}

final NotifierProvider<SidebarCollapsedNotifier, bool>
sidebarCollapsedProvider = NotifierProvider<SidebarCollapsedNotifier, bool>(
  SidebarCollapsedNotifier.new,
);
