import 'dart:async';

import '../domain/phoneme_hint_telemetry.dart';

typedef PhonemeHintEventPoster =
    Future<void> Function(List<Map<String, Object?>> events);

/// 音素提示埋点的上报队列。
///
/// 为什么不在每次曝光时直接 POST：口语对练和精讲层一次交互能连出好几条曝光，
/// 逐条请求既费流量又容易被限流。这里攒到 [batchSize] 条或等 [flushDelay]
/// 再一次性发；失败整批放回队首，等下一轮重试，不做指数退避（埋点丢一点不影响功能）。
class PhonemeHintEventQueue {
  PhonemeHintEventQueue({
    required PhonemeHintEventPoster post,
    this.batchSize = 20,
    this.flushDelay = const Duration(seconds: 5),
    this.capacity = 60,
  }) : _post = post;

  final PhonemeHintEventPoster _post;
  final int batchSize;
  final Duration flushDelay;

  /// 待发上限：离线久了不至于无限攒着占内存。
  final int capacity;

  final List<Map<String, Object?>> _pending = <Map<String, Object?>>[];
  Timer? _timer;
  bool _sending = false;

  int get pendingCount => _pending.length;

  void add(PhonemeHintEvent event) {
    _pending.add(<String, Object?>{
      ...event.toJson(),
      'kind': event.tappedPhoneme == null ? 'exposure' : 'tap',
    });
    if (_pending.length > capacity) {
      _pending.removeRange(0, _pending.length - capacity);
    }
    if (_pending.length >= batchSize) {
      unawaited(flush());
    } else {
      _timer ??= Timer(flushDelay, () => unawaited(flush()));
    }
  }

  Future<void> flush() async {
    _timer?.cancel();
    _timer = null;
    if (_sending || _pending.isEmpty) {
      return;
    }
    _sending = true;
    final List<Map<String, Object?>> batch =
        List<Map<String, Object?>>.of(_pending);
    _pending.clear();
    try {
      await _post(batch);
    } catch (_) {
      _pending.insertAll(0, batch);
      if (_pending.length > capacity) {
        _pending.removeRange(capacity, _pending.length);
      }
    } finally {
      _sending = false;
      if (_pending.isNotEmpty && _timer == null) {
        _timer = Timer(flushDelay, () => unawaited(flush()));
      }
    }
  }

  void dispose() {
    _timer?.cancel();
    _timer = null;
    _pending.clear();
  }
}
