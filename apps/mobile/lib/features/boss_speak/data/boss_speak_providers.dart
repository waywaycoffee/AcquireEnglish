import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../authentication/presentation/auth_session.dart';
import '../../settings/presentation/settings_provider.dart';
import 'boss_speak_judge.dart';
import 'boss_speak_judge_remote.dart';
import 'boss_speak_store.dart';

/// 判题器：已登录走服务端双维判断（伴读同源通道），未登录或网络异常退回本地规则。
final Provider<BossSpeakJudge> bossSpeakJudgeProvider = Provider<BossSpeakJudge>((Ref ref) {
  final String token = ref.watch(authSessionProvider).accessToken;
  final String baseUrl = ref.watch(learningSettingsProvider).resolvedCloudApiBaseUrl;
  return RemoteBossSpeakJudge(apiBaseUrl: baseUrl, authToken: token);
});

final FutureProvider<BossSpeakStore?> bossSpeakStoreProvider =
    FutureProvider<BossSpeakStore?>((Ref ref) async {
  try {
    return BossSpeakStore(await SharedPreferences.getInstance());
  } catch (_) {
    return null;
  }
});
