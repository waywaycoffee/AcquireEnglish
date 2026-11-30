import 'dart:async';
import 'dart:convert';

import 'package:hive_ce/hive.dart';

import '../../authentication/presentation/account_storage.dart';
import '../domain/daily_fortune.dart';

const String _fortuneBaseKey = 'daily_fortune_v1';

class DailyFortuneStore {
  DailyFortuneStore(this.account);

  final String account;

  String get _key => studyStorageKey(_fortuneBaseKey, account);

  DailyFortune? loadToday([DateTime? now]) {
    final String today = DailyFortune.dayKeyOf(now);
    final DailyFortune? saved = _read();
    if (saved == null) return null;
    if (saved.dayKey != today) return null;
    return saved;
  }

  bool hasDrawnToday([DateTime? now]) => loadToday(now) != null;

  /// Draw once per day. Re-opening returns the same result.
  DailyFortune drawOrLoad([DateTime? now]) {
    final DailyFortune? existing = loadToday(now);
    if (existing != null) return existing;
    final DailyFortune fresh = DailyFortune.generate(
      dayKey: DailyFortune.dayKeyOf(now),
    );
    _write(fresh);
    return fresh;
  }

  DailyFortune? _read() {
    if (!Hive.isBoxOpen('prefs')) return null;
    final String? raw = Hive.box<String>('prefs').get(_key);
    if (raw == null || raw.isEmpty) return null;
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return DailyFortune.fromJson(Map<String, dynamic>.from(decoded));
    } catch (_) {
      return null;
    }
  }

  void _write(DailyFortune fortune) {
    if (!Hive.isBoxOpen('prefs')) return;
    unawaited(
      Hive.box<String>('prefs').put(_key, jsonEncode(fortune.toJson())),
    );
  }
}
