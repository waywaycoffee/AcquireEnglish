import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:hive_ce/hive.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// Legacy prefs key (older installs may still have it).
const String kAuthSourceGuideCompleteKey = 'auth_source_guide_complete_v4';

const String _noticeKey = 'internal_beta_notice_version';
String? _noticeVersion;

Future<void> restoreLaunchNotices() async {
  if (!Hive.isBoxOpen('prefs')) return;
  if (readAuthSourceGuideCompletedSync()) markSessionSplashDone();
  try {
    final PackageInfo info = await PackageInfo.fromPlatform().timeout(
      const Duration(seconds: 1),
    );
    _noticeVersion = '${info.version}+${info.buildNumber}';
    if (readSessionSplashDone() &&
        Hive.box<String>('prefs').get(_noticeKey) == _noticeVersion) {
      markSessionBetaNoticeDismissed();
    }
  } catch (_) {
    // Unknown versions must still show the notice.
  }
}

Future<void> rememberBetaNotice() async {
  final String? version = _noticeVersion;
  if (version == null || !Hive.isBoxOpen('prefs')) return;
  try {
    await Hive.box<String>('prefs').put(_noticeKey, version);
  } catch (_) {
    // A failed write only causes the notice to appear on the next launch.
  }
}

bool _sessionSplashDone = false;

/// Notifies when cold-start splash is dismissed (for overlays gated behind it).
final ValueNotifier<bool> sessionSplashDoneListenable = ValueNotifier<bool>(
  false,
);

bool readSessionSplashDone() => _sessionSplashDone;

void markSessionSplashDone() {
  _sessionSplashDone = true;
  if (sessionSplashDoneListenable.value != true) {
    sessionSplashDoneListenable.value = true;
  }
}

/// Process-lifetime flag: 内测须知 has been dismissed this launch.
///
/// Heavy boot (catalog sync, subtitle scan, WorkManager) waits on this so the
/// tap that closes the notice can paint the home shell first.
final ValueNotifier<bool> sessionBetaNoticeDismissed = ValueNotifier<bool>(
  false,
);

void markSessionBetaNoticeDismissed() {
  if (!sessionBetaNoticeDismissed.value) {
    sessionBetaNoticeDismissed.value = true;
  }
}

/// Completes when the startup notice is gone. Also completes on startup if this version was acknowledged.
Future<void> waitUntilSessionBetaNoticeDismissed() {
  if (sessionBetaNoticeDismissed.value) {
    return Future<void>.value();
  }
  final Completer<void> done = Completer<void>();
  void listener() {
    if (!sessionBetaNoticeDismissed.value) return;
    sessionBetaNoticeDismissed.removeListener(listener);
    if (!done.isCompleted) done.complete();
  }

  sessionBetaNoticeDismissed.addListener(listener);
  return done.future;
}

bool readAuthSourceGuideCompletedSync() {
  if (_sessionSplashDone) return true;
  if (!Hive.isBoxOpen('prefs')) return false;
  return Hive.box<String>('prefs').get(kAuthSourceGuideCompleteKey) == '1';
}

Future<void> markAuthSourceGuideCompleted() async {
  markSessionSplashDone();
  if (!Hive.isBoxOpen('prefs')) return;
  await Hive.box<String>('prefs').put(kAuthSourceGuideCompleteKey, '1');
}
