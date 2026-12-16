import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_ce/hive.dart';

import '../../authentication/presentation/account_storage.dart';
import '../../authentication/presentation/auth_session.dart';
import '../../word_guard/domain/word_guard_collectibles.dart';
import '../../word_guard/presentation/word_guard_collectibles_provider.dart';
import 'acquire_api_client.dart';

final forestSyncProvider = Provider<ForestSync>((ref) {
  final account = ref.watch(studyAccountProvider);
  final token = ref.watch(authSessionProvider.select((s) => s.accessToken));
  final sync = ForestSync(ref, account, token);
  ref.onDispose(sync.dispose);
  if (account.isNotEmpty && token.isNotEmpty) {
    ref.listen(wordGuardCollectiblesProvider, (_, next) => sync.edited(next));
  }
  return sync;
});

typedef _Json = Map<String, dynamic>;

class ForestSync {
  ForestSync(this.ref, this.account, this.token) {
    final stamp = _metadata()['last'];
    if (stamp is int) status.value = _label(stamp);
  }

  final Ref ref;
  final String account;
  final String token;
  final status = ValueNotifier<String>('森林存档尚未同步');
  static const path = 'api/forest-backup';
  Timer? _timer;
  Future<bool>? _running;
  bool _closed = false;
  String? _restoring;
  int _failures = 0;
  String get _key => studyStorageKey('forest_sync_v1', account);
  Box<String> get _box => Hive.box<String>('prefs');

  _Json _metadata() {
    if (account.isEmpty || !Hive.isBoxOpen('prefs')) return {};
    return jsonDecode(_box.get(_key) ?? '{}') as _Json;
  }

  String _label(int ms) =>
      '森林存档上次同步 ${DateTime.fromMillisecondsSinceEpoch(ms).toString().substring(0, 16)}';

  void dispose() {
    _closed = true;
    _timer?.cancel();
    status.dispose();
  }

  void edited(WordGuardCollectiblesState next) {
    if (_closed || jsonEncode(next.toJson()) == _restoring) return;
    status.value = '森林存档有新进度，等待同步';
    _schedule(4);
  }

  void _schedule(int seconds) {
    _timer?.cancel();
    _timer = Timer(Duration(seconds: seconds), () => unawaited(run()));
  }

  Future<bool> run() {
    if (_closed || account.isEmpty || token.isEmpty) return Future.value(false);
    return _running ??= _attempt().whenComplete(() => _running = null);
  }

  void _check() {
    if (_closed ||
        !ref.mounted ||
        ref.read(studyAccountProvider) != account ||
        ref.read(authSessionProvider).accessToken != token) {
      throw StateError('账号已切换');
    }
  }

  _Json _local() =>
      ref.read(wordGuardCollectiblesProvider).toJson().cast<String, dynamic>();

  Future<bool> _attempt() async {
    _timer?.cancel();
    status.value = '正在同步森林存档…';
    try {
      _check();
      final api = ref.read(acquireApiClientProvider);
      final meta = _metadata();
      final random = Random.secure();
      meta['client'] ??= List.generate(
        16,
        (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ).join();
      for (var i = 0; i < 5; i++) {
        _check();
        var cloud = await api.documentBackup(path, token: token);
        _check();
        final local = _local();
        final before = meta['base'];
        final pending = meta['pending'] as _Json?;
        final clean =
            jsonEncode(before ?? const WordGuardCollectiblesState().toJson()) ==
            jsonEncode(local);
        if (pending != null || !clean) {
          final op =
              pending ??
              <String, dynamic>{
                'version': 1,
                'client': meta['client'],
                'sequence': (meta['sequence'] as int? ?? 0) + 1,
                'base': before,
                'local': local,
              };
          // Persist before sending. A lost reply replays the same operation.
          meta['pending'] = op;
          await _box.put(_key, jsonEncode(meta));
          _check();
          try {
            cloud = await api.documentBackup(
              path,
              token: token,
              revision: cloud.revision,
              state: op,
            );
          } on DioException catch (error) {
            if (_detail(error) == 'forest_revision_conflict') continue;
            // Older servers reject unknown save fields before writing anything.
            if (error.response?.statusCode != 422 ||
                cloud.state?.containsKey('endlessDay') == true)
              rethrow;
            _check();
            final legacy = _Json.from(op);
            for (final key in ['base', 'local']) {
              final snapshot = op[key] as _Json?;
              if (snapshot == null) continue;
              legacy[key] = _Json.from(snapshot)
                ..remove('endlessDay')
                ..remove('endlessBest');
            }
            cloud = await api.documentBackup(
              path,
              token: token,
              revision: cloud.revision,
              state: legacy,
            );
          }
          _check();
          if (cloud.state == null) throw StateError('云端未确认写入');
          meta.remove('pending');
          meta['sequence'] = op['sequence'];
          // Edits made during upload are relative to the local snapshot sent,
          // not the merged cloud wallet. Send their delta before replacing it.
          if (jsonEncode(op['local']) != jsonEncode(_local())) {
            meta['base'] = op['local'];
            await _box.put(_key, jsonEncode(meta));
            continue;
          }
        } else if (cloud.state == null &&
            before != null &&
            (meta['revision'] ?? 0) != 0) {
          throw StateError('云端存档丢失');
        }
        var next = cloud.state == null
            ? const WordGuardCollectiblesState()
            : WordGuardCollectiblesState.fromJson(cloud.state!);
        if (cloud.state != null && !cloud.state!.containsKey('endlessDay')) {
          final current = ref.read(wordGuardCollectiblesProvider);
          next = next.copyWith(
            endlessDay: current.endlessDay,
            endlessBest: current.endlessBest,
          );
        }
        final stamp = DateTime.now().millisecondsSinceEpoch;
        meta.addAll({
          'base': next.toJson(),
          'revision': cloud.revision,
          'last': stamp,
        });
        _restoring = jsonEncode(next.toJson());
        try {
          if (_restoring == jsonEncode(_local())) {
            await _box.put(_key, jsonEncode(meta));
          } else {
            await ref
                .read(wordGuardCollectiblesProvider.notifier)
                .restoreForest(account, next, _key, jsonEncode(meta));
          }
        } finally {
          _restoring = null;
        }
        _check();
        if (jsonEncode(_local()) != jsonEncode(next.toJson())) continue;
        _failures = 0;
        status.value = _label(stamp);
        return true;
      }
    } catch (error) {
      if (_closed) return false;
      if (error is DioException &&
          _detail(error) == 'forest_balance_conflict') {
        status.value = '多台设备的支出超过余额，已保留本机存档，请补足云端余额后重试';
        return false;
      }
    }
    if (!_closed) {
      status.value = '森林存档未同步，已保留本机进度，将自动重试';
      _schedule(min(300, 10 << min(_failures++, 5)));
    }
    return false;
  }

  String? _detail(DioException error) {
    final body = error.response?.data;
    return body is Map ? body['detail']?.toString() : null;
  }
}
