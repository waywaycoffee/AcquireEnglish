import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:hive_ce/hive.dart';

/// The guide is completed when the user explicitly enters the app.
const String kAuthSourceGuideCompleteKey = 'auth_source_guide_complete_v4';

// Bump only when the notice content changes.
const String kBetaNoticeKey = 'internal_beta_notice_ack_v1';

void restoreStartupAcknowledgements() {
  if (!Hive.isBoxOpen('prefs')) return;
  if (readAuthSourceGuideCompletedSync()) markSessionSplashDone();
  if (Hive.box<String>('prefs').get(kBetaNoticeKey) == '1') {
    sessionBetaNoticeDismissed.value = true;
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
    if (Hive.isBoxOpen('prefs')) {
      unawaited(Hive.box<String>('prefs').put(kBetaNoticeKey, '1').catchError((Object error) {
        debugPrint('Could not persist beta acknowledgement: $error');
      }));
    }
  }
}

/// Completes when the startup notice is gone. Does not time out: production
/// always shows the notice after 启动页. Tests that never show it simply never
/// await this.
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
