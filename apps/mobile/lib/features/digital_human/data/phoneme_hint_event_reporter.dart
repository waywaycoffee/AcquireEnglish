import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../sync/data/acquire_api_client.dart';
import 'phoneme_hint_event_queue.dart';

/// 生产装配：队列的发送端接 [AcquireApiClient]（自带 token 与云端 baseUrl）。
///
/// 拆成独立文件，让 [PhonemeHintEventQueue] 保持纯 Dart，可以在没有 Flutter
/// 运行时的环境里直接跑单测。
final Provider<PhonemeHintEventQueue> phonemeHintEventQueueProvider =
    Provider<PhonemeHintEventQueue>((Ref ref) {
  final AcquireApiClient api = ref.watch(acquireApiClientProvider);
  final PhonemeHintEventQueue queue = PhonemeHintEventQueue(
    post: api.postPhonemeHintEvents,
  );
  ref.onDispose(queue.dispose);
  return queue;
});
