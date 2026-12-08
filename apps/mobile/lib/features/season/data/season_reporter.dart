import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/season_api.dart';
import '../domain/season_models.dart';

/// 赛季上报入口：业务侧只调这里，不直接碰 HTTP。
///
/// 先用离线队列落盘再尝试发送，失败留在队列；服务端按
/// user_id + day_key + kind + ref_id 幂等，重传不会多计分。
class SeasonReporter {
  SeasonReporter(this._ref);

  final Ref _ref;

  Future<void> _send(List<SeasonEvent> events) async {
    final SeasonApi api = _ref.read(seasonApiProvider);
    final SeasonOutbox? outbox = await _ref.read(seasonOutboxProvider.future);
    if (outbox == null) {
      try {
        await api.report(events);
      } catch (_) {
        // 本地存储不可用时直接放弃，不阻塞学习流程。
      }
      return;
    }
    await outbox.enqueue(events);
    await outbox.flush(api);
  }

  String _now() => DateTime.now().toIso8601String();

  /// 复习卡评为 good/easy：+1（同词每日只计一次，服务端去重）
  Future<void> reviewCard(String wordId) => _send(<SeasonEvent>[
        SeasonEvent(kind: 'review_card', refId: wordId, eventTime: _now()),
      ]);

  /// 新学语块：+3
  Future<void> phraseLearned(String phraseId) => _send(<SeasonEvent>[
        SeasonEvent(kind: 'phrase_new', refId: phraseId, eventTime: _now()),
      ]);

  /// 语法关卡通关：按星级 8/6/4 分，每日计 3 次
  Future<void> grammarLevelClear(String levelId, {required int stars}) =>
      _send(<SeasonEvent>[
        SeasonEvent(
          kind: 'grammar_level',
          refId: levelId,
          eventTime: _now(),
          stars: stars.clamp(1, 3),
        ),
      ]);

  /// 连续学习打卡：+5
  Future<void> dailyCheckin(String dayKey) => _send(<SeasonEvent>[
        SeasonEvent(kind: 'checkin', refId: dayKey, eventTime: _now()),
      ]);

  /// 精听有效时长：每 15 分钟 +4
  Future<void> listeningMinutes(String sessionId, int minutes) {
    if (minutes < 15) return Future<void>.value();
    return _send(<SeasonEvent>[
      SeasonEvent(
        kind: 'listening',
        refId: sessionId,
        eventTime: _now(),
        minutes: minutes.toDouble(),
      ),
    ]);
  }

  /// 塔防首通：+8，三星额外 +4
  Future<void> towerDefenseFirstClear(String stageId, {bool threeStars = false}) async {
    await _send(<SeasonEvent>[
      SeasonEvent(kind: 'td_clear', refId: stageId, eventTime: _now()),
      if (threeStars)
        SeasonEvent(kind: 'td_clear_3star', refId: stageId, eventTime: _now()),
    ]);
  }

  /// 宠物进化到 T2/T3：一次性 +10/+20
  Future<void> petEvolved(String petId, {required int tier}) {
    if (tier != 2 && tier != 3) return Future<void>.value();
    return _send(<SeasonEvent>[
      SeasonEvent(kind: 'pet_t$tier', refId: petId, eventTime: _now()),
    ]);
  }

  /// 启动或回到首页时补传历史事件。
  Future<void> flushPending() async {
    final SeasonOutbox? outbox = await _ref.read(seasonOutboxProvider.future);
    if (outbox == null) return;
    await outbox.flush(_ref.read(seasonApiProvider));
  }
}

final Provider<SeasonReporter> seasonReporterProvider = Provider<SeasonReporter>((Ref ref) {
  return SeasonReporter(ref);
});
