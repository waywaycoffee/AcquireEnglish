import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'boss_speak_judge.dart';
import 'boss_speak_store.dart';

/// 判题器：默认本地兜底，线上替换成伴读接口实现即可。
final Provider<BossSpeakJudge> bossSpeakJudgeProvider = Provider<BossSpeakJudge>((Ref ref) {
  return const LocalBossSpeakJudge();
});

final FutureProvider<BossSpeakStore?> bossSpeakStoreProvider =
    FutureProvider<BossSpeakStore?>((Ref ref) async {
  try {
    return BossSpeakStore(await SharedPreferences.getInstance());
  } catch (_) {
    return null;
  }
});
