import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../authentication/presentation/auth_session.dart';
import '../../settings/presentation/settings_provider.dart';
import 'learn_loop_client.dart';

/// Player / video meaningful listen → ECS `meaningful_listen` (listening dim).
Future<void> reportMeaningfulListen(
  WidgetRef ref, {
  required String materialId,
  double completionRatio = 0.72,
  int watchedSeconds = 0,
  String module = 'player',
}) async {
  if (!ref.read(authSessionProvider).isLoggedIn) return;
  final String mid = materialId.trim();
  if (mid.isEmpty) return;
  try {
    await LearnLoopClient(
      apiBaseUrl: ref.read(learningSettingsProvider).resolvedCloudApiBaseUrl,
      authToken: ref.read(authSessionProvider).accessToken,
    ).postEvent(
      module: module,
      eventType: 'meaningful_listen',
      eventId: 'meaningful_listen_$mid',
      payload: <String, Object?>{
        'material_id': mid,
        'completion_ratio': completionRatio.clamp(0, 1),
        if (watchedSeconds > 0) 'watched_seconds': watchedSeconds,
      },
    );
  } catch (_) {}
}