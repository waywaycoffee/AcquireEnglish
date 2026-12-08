import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../data/repository/network_repository.dart';
import '../domain/season_models.dart';

/// 赛季接口：路径沿用仓库约定（`api/xxx`），鉴权与 baseUrl 走全局 NetworkRepository。
class SeasonApi {
  SeasonApi(this._dio);

  final Dio _dio;

  Future<Map<String, dynamic>> _get(String path, {Map<String, dynamic>? query}) async {
    final Response<Map<String, dynamic>> res =
        await _dio.get<Map<String, dynamic>>(path, queryParameters: query);
    return res.data ?? const <String, dynamic>{};
  }

  Future<SeasonStatus> fetchStatus() async =>
      SeasonStatus.fromJson(await _get('api/season/current'));

  Future<SeasonBoard> fetchBoard({
    required String scope,
    required String range,
    int? groupId,
    int page = 1,
    int pageSize = 20,
  }) async {
    final Map<String, dynamic> data = await _get(
      'api/season/leaderboard',
      query: <String, dynamic>{
        'scope': scope,
        'range': range,
        'page': page,
        'page_size': pageSize,
        if (groupId != null) 'group_id': groupId,
      },
    );
    return SeasonBoard.fromJson(data);
  }

  Future<Map<String, dynamic>> report(List<SeasonEvent> events) async {
    final Response<Map<String, dynamic>> res = await _dio.post<Map<String, dynamic>>(
      'api/season/report',
      data: <String, dynamic>{
        'events': events.map((SeasonEvent e) => e.toJson()).toList(growable: false),
      },
    );
    return res.data ?? const <String, dynamic>{};
  }
}

final Provider<SeasonApi> seasonApiProvider = Provider<SeasonApi>((Ref ref) {
  return SeasonApi(ref.watch(networkRepositoryProvider));
});

/// 我的赛季状态（周榜 + 赛季榜各一份）。
final seasonStatusProvider = FutureProvider<SeasonStatus>((Ref ref) {
  return ref.watch(seasonApiProvider).fetchStatus();
});

/// 榜单：(scope, range) 作为 family 键。
final seasonBoardProvider =
    FutureProvider.family<SeasonBoard, ({String scope, String range})>((Ref ref, key) {
  return ref.watch(seasonApiProvider).fetchBoard(scope: key.scope, range: key.range);
});

/// 离线队列：断网先落盘，恢复后批量补传（服务端幂等键保证不重复计分）。
class SeasonOutbox {
  SeasonOutbox(this._prefs);

  static const String _key = 'season_outbox.v1';
  static const int _maxBatch = 200;
  static const int _maxPending = 600;

  final SharedPreferences _prefs;

  List<SeasonEvent> pending() {
    final String? raw = _prefs.getString(_key);
    if (raw == null || raw.isEmpty) return <SeasonEvent>[];
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! List) return <SeasonEvent>[];
      return decoded
          .whereType<Map<dynamic, dynamic>>()
          .map((Map<dynamic, dynamic> e) =>
              SeasonEvent.fromJson(e.cast<String, dynamic>()))
          .toList(growable: false);
    } catch (_) {
      return <SeasonEvent>[];
    }
  }

  Future<void> enqueue(List<SeasonEvent> events) async {
    if (events.isEmpty) return;
    final List<SeasonEvent> merged = <SeasonEvent>[...pending(), ...events];
    final Set<String> seen = <String>{};
    final List<SeasonEvent> deduped = <SeasonEvent>[];
    for (final SeasonEvent e in merged.reversed) {
      if (!seen.add(e.dedupeKey)) continue;
      deduped.add(e);
      if (deduped.length >= _maxPending) break;
    }
    await _write(deduped.reversed.toList(growable: false));
  }

  Future<void> clear() => _prefs.remove(_key);

  Future<void> _write(List<SeasonEvent> events) async {
    await _prefs.setString(_key, encodeSeasonEvents(events));
  }

  /// 返回仍需重试的事件（失败时保留）。
  Future<List<SeasonEvent>> flush(SeasonApi api) async {
    final List<SeasonEvent> all = pending();
    if (all.isEmpty) return <SeasonEvent>[];
    final List<SeasonEvent> rest = <SeasonEvent>[];
    for (int i = 0; i < all.length; i += _maxBatch) {
      final List<SeasonEvent> batch =
          all.sublist(i, (i + _maxBatch > all.length) ? all.length : i + _maxBatch);
      try {
        await api.report(batch);
      } catch (_) {
        rest.addAll(batch);
      }
    }
    await _write(rest);
    return rest;
  }
}

final seasonOutboxProvider = FutureProvider<SeasonOutbox?>((Ref ref) async {
  try {
    return SeasonOutbox(await SharedPreferences.getInstance());
  } catch (_) {
    return null;
  }
});
