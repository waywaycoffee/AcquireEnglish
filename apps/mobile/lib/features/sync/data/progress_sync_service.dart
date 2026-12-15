import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_ce/hive.dart';

import '../../authentication/presentation/account_storage.dart';
import '../../authentication/presentation/auth_session.dart';
import 'acquire_api_client.dart';

final Provider<ProgressSyncService> progressSyncServiceProvider =
    Provider<ProgressSyncService>((Ref ref) {
      return ProgressSyncService(
        ref.watch(acquireApiClientProvider),
        account: ref.watch(studyAccountProvider),
        token: ref.watch(authSessionProvider.select((s) => s.accessToken)),
      );
    });

class ProgressSyncService {
  ProgressSyncService(this._api, {this.account = '', this.token = ''});
  final String account;
  final String token;
  String get _prefix => 'v2:${Uri.encodeComponent(account)}:';

  final AcquireApiClient _api;
  DateTime? _lastPushAt;
  String? _lastKey;

  static const String _boxName = 'progress_lww_v1';

  Future<Box<dynamic>> _box() async {
    if (Hive.isBoxOpen(_boxName)) {
      return Hive.box<dynamic>(_boxName);
    }
    return Hive.openBox<dynamic>(_boxName);
  }

  Future<DateTime?> localUpdatedAt(String lessonId) async {
    final Box<dynamic> box = await _box();
    final Object? raw = box.get('$_prefix$lessonId');
    if (raw is! Map) {
      return null;
    }
    final Object? iso = raw['updatedAt'];
    if (iso is! String || iso.isEmpty) {
      return null;
    }
    return DateTime.tryParse(iso);
  }

  Future<void> rememberLocal({
    required String lessonId,
    required double positionSec,
    required DateTime updatedAt,
    bool completed = false,
  }) async {
    final Box<dynamic> box = await _box();
    await box.put('$_prefix$lessonId', <String, dynamic>{
      'positionSec': positionSec,
      'completed': completed,
      'updatedAt': updatedAt.toUtc().toIso8601String(),
    });
  }

  /// Prefer cloud progress when its [updatedAt] is strictly newer than local.
  /// Falls back to farther-position heuristic when local timestamp is missing.
  Future<AcquireProgressDto?> pickWinner({
    required String lessonId,
    required double localPositionSec,
    required AcquireProgressDto? remote,
  }) async {
    if (remote == null || remote.positionSec <= 1) {
      return null;
    }
    final DateTime? localAt = await localUpdatedAt(lessonId);
    if (localAt != null) {
      if (remote.updatedAt.toUtc().isAfter(localAt.toUtc())) {
        return remote;
      }
      return null;
    }
    final int localMs = (localPositionSec * 1000).round();
    final int cloudMs = (remote.positionSec * 1000).round();
    if (cloudMs > localMs + 1500) {
      return remote;
    }
    return null;
  }

  Future<void> pushThrottled({
    required String courseId,
    required String lessonId,
    required double positionSec,
    bool completed = false,
    Duration minInterval = const Duration(seconds: 2),
  }) async {
    // Key must not include the playhead second. Position ticks change every
    // second, which bypassed minInterval and upserted progress ~1Hz.
    final String key = '$courseId|$lessonId|$completed';
    final DateTime now = DateTime.now().toUtc();
    if (_lastKey == key &&
        _lastPushAt != null &&
        now.difference(_lastPushAt!) < minInterval) {
      return;
    }
    _lastKey = key;
    _lastPushAt = now;
    if (account.isEmpty || token.isEmpty) return;
    final box = await _box();
    final storage = '$_prefix$lessonId';
    final row = <String, dynamic>{
      'courseId': courseId,
      'lessonId': lessonId,
      'positionSec': positionSec,
      'updatedAt': now.toIso8601String(),
      'completed': completed,
      'pending': true,
    };
    await box.put(storage, row);
    try {
      await _send(box, storage, row);
    } catch (_) {
      // The original timestamp stays on disk for the next account sync.
    }
  }

  Future<void> _send(
    Box<dynamic> box,
    String storage,
    Map<dynamic, dynamic> row,
  ) async {
    final saved = await _api.upsertProgress(
      courseId: row['courseId'] as String,
      lessonId: row['lessonId'] as String,
      positionSec: (row['positionSec'] as num).toDouble(),
      completed: row['completed'] as bool,
      clientUpdatedAt: DateTime.parse(row['updatedAt'] as String),
      token: token,
    );
    final current = box.get(storage);
    if (current is Map && current['updatedAt'] == row['updatedAt']) {
      await box.put(storage, <String, dynamic>{
        'positionSec': saved.positionSec,
        'completed': saved.completed,
        'updatedAt': saved.updatedAt.toUtc().toIso8601String(),
      });
    }
  }

  Future<void> syncPending() async {
    if (account.isEmpty || token.isEmpty) return;
    final box = await _box();
    final pending = box.keys
        .whereType<String>()
        .where((key) => key.startsWith(_prefix))
        .toList();
    for (final key in pending) {
      final row = box.get(key);
      if (row is Map && row['pending'] == true) await _send(box, key, row);
    }
    await _api.listProgress();
  }

  Future<Map<String, AcquireProgressDto>> pullIndexed() async {
    try {
      final List<AcquireProgressDto> rows = await _api.listProgress();
      return <String, AcquireProgressDto>{
        for (final AcquireProgressDto row in rows) row.lessonId: row,
      };
    } catch (_) {
      return const <String, AcquireProgressDto>{};
    }
  }
}
