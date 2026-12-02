import 'dart:convert';

import 'package:hive_ce/hive.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../authentication/presentation/account_storage.dart';
import '../../daily_path/data/today_journey_store.dart';
import '../domain/companion_teach_policy.dart';

/// One deferred 精讲 knowledge point captured during video / reading.
class CompanionTeachQueueItem {
  const CompanionTeachQueueItem({
    required this.materialType,
    required this.materialId,
    required this.excerpt,
    required this.passage,
    required this.time,
    this.timeSeconds,
    this.chinese = '',
    this.id = '',
  });

  final String id;
  final String materialType;
  final String materialId;
  final String excerpt;
  final String passage;

  /// Wall-clock moment when the point was recorded.
  final DateTime time;

  /// Optional media timeline position (video cue / page index).
  final double? timeSeconds;
  final String chinese;

  String get fingerprint {
    final String mid = materialId.trim().toLowerCase();
    final String ex = excerpt.trim().toLowerCase();
    return '$materialType|$mid|$ex';
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'materialType': materialType,
        'materialId': materialId,
        'excerpt': excerpt,
        'passage': passage,
        'time': time.toIso8601String(),
        if (timeSeconds != null) 'timeSeconds': timeSeconds,
        if (chinese.trim().isNotEmpty) 'chinese': chinese.trim(),
      };

  factory CompanionTeachQueueItem.fromJson(Map<String, Object?> json) {
    final Object? rawTime = json['time'];
    DateTime parsed = DateTime.now();
    if (rawTime is String && rawTime.trim().isNotEmpty) {
      parsed = DateTime.tryParse(rawTime.trim()) ?? parsed;
    }
    final Object? rawSec = json['timeSeconds'];
    double? seconds;
    if (rawSec is num) {
      seconds = rawSec.toDouble();
    } else if (rawSec is String) {
      seconds = double.tryParse(rawSec);
    }
    return CompanionTeachQueueItem(
      id: '${json['id'] ?? ''}'.trim(),
      materialType: '${json['materialType'] ?? 'episode'}'.trim().isEmpty
          ? 'episode'
          : '${json['materialType']}'.trim(),
      materialId: '${json['materialId'] ?? ''}'.trim(),
      excerpt: '${json['excerpt'] ?? ''}'.trim(),
      passage: '${json['passage'] ?? ''}'.trim(),
      time: parsed,
      timeSeconds: seconds,
      chinese: '${json['chinese'] ?? ''}'.trim(),
    );
  }
}

/// Hive-backed daily queue for [CompanionTeachPolicy.jingjiang].
///
/// Pattern mirrors [TodayJourneyStore]: JSON in the `prefs` box, keyed by
/// account + calendar day.
class CompanionTeachQueueStore {
  CompanionTeachQueueStore(String account, DateTime date)
      : _key =
            'companionTeachQueue:${Uri.encodeComponent(account)}:'
            '${date.year}-${date.month}-${date.day}';

  CompanionTeachQueueStore.forAccount(String account, [DateTime? date])
      : this(account, date ?? DateTime.now());

  final String _key;
  Map<String, Object?>? _cached;

  static const int maxItems = 24;
  static const Duration enqueueCooldown = Duration(seconds: 45);

  Box<String>? get _prefs =>
      Hive.isBoxOpen('prefs') ? Hive.box<String>('prefs') : null;

  bool get canPersist => Hive.isBoxOpen('prefs');

  Map<String, Object?> _read() {
    final Map<String, Object?>? hit = _cached;
    if (hit != null) return hit;
    final String? raw = _prefs?.get(_key);
    if (raw != null) {
      try {
        final Object? decoded = jsonDecode(raw);
        if (decoded is Map) {
          final Map<String, Object?> mapped =
              Map<String, Object?>.from(decoded);
          _cached = mapped;
          return mapped;
        }
      } on FormatException {
        // Recover from corrupt local queue.
      }
    }
    final Map<String, Object?> empty = <String, Object?>{};
    _cached = empty;
    return empty;
  }

  Future<void> _write(Map<String, Object?> next) async {
    _cached = next;
    await _prefs?.put(_key, jsonEncode(next));
  }

  List<CompanionTeachQueueItem> get items {
    final Object? raw = _read()['items'];
    if (raw is! List) return const <CompanionTeachQueueItem>[];
    final List<CompanionTeachQueueItem> out = <CompanionTeachQueueItem>[];
    for (final Object? row in raw) {
      if (row is! Map) continue;
      final CompanionTeachQueueItem item =
          CompanionTeachQueueItem.fromJson(Map<String, Object?>.from(row));
      if (item.excerpt.isEmpty && item.passage.isEmpty) continue;
      out.add(item);
    }
    return List<CompanionTeachQueueItem>.unmodifiable(out);
  }

  int get length => items.length;

  bool get isEmpty => items.isEmpty;

  bool get isNotEmpty => items.isNotEmpty;

  /// User tapped「稍后再说」on today's batch prompt.
  bool get promptDismissed => _read()['promptDismissed'] == true;

  /// Batch session finished (queue cleared after teach).
  bool get batchCompleted => _read()['batchCompleted'] == true;

  DateTime? get lastEnqueueAt {
    final Object? raw = _read()['lastEnqueueAt'];
    if (raw is! String || raw.trim().isEmpty) return null;
    return DateTime.tryParse(raw.trim());
  }

  /// Gate: today's video + reading quotas done, queue has points, not finished.
  bool canOfferBatch(TodayStudyPlan plan) {
    if (!plan.quotasConfigured) return false;
    if (!plan.videoDone || !plan.readingDone) return false;
    if (isEmpty || batchCompleted) return false;
    return true;
  }

  /// Home / ball should surface the CTA when [canOfferBatch] and not dismissed.
  bool shouldPromptBatch(TodayStudyPlan plan) =>
      canOfferBatch(plan) && !promptDismissed;

  /// Silently record a pause / knowledge moment. No-op when policy is not
  /// 精讲, excerpt empty, duplicate fingerprint, or within cooldown.
  Future<bool> enqueueSilent({
    required CompanionTeachPolicy policy,
    required String materialType,
    required String materialId,
    required String excerpt,
    String passage = '',
    String chinese = '',
    DateTime? time,
    double? timeSeconds,
    bool force = false,
  }) async {
    if (!policy.recordsSilently) return false;
    final String ex = excerpt.trim();
    final String pass = passage.trim().isNotEmpty ? passage.trim() : ex;
    if (ex.isEmpty && pass.isEmpty) return false;

    final DateTime now = time ?? DateTime.now();
    if (!force) {
      final DateTime? last = lastEnqueueAt;
      if (last != null && now.difference(last) < enqueueCooldown) {
        return false;
      }
    }

    final CompanionTeachQueueItem candidate = CompanionTeachQueueItem(
      id: '${now.millisecondsSinceEpoch}',
      materialType: materialType.trim().isEmpty ? 'episode' : materialType.trim(),
      materialId: materialId.trim(),
      excerpt: ex.isNotEmpty
          ? (ex.length > 400 ? '${ex.substring(0, 400)}…' : ex)
          : (pass.length > 280 ? '${pass.substring(0, 280)}…' : pass),
      passage: pass.length > 1600 ? '${pass.substring(0, 1600)}…' : pass,
      time: now,
      timeSeconds: timeSeconds,
      chinese: chinese.trim(),
    );

    final List<CompanionTeachQueueItem> current = items.toList(growable: true);
    if (current.any(
      (CompanionTeachQueueItem e) => e.fingerprint == candidate.fingerprint,
    )) {
      return false;
    }
    current.add(candidate);
    while (current.length > maxItems) {
      current.removeAt(0);
    }

    await _write(<String, Object?>{
      ..._read(),
      'items': current.map((CompanionTeachQueueItem e) => e.toJson()).toList(),
      'lastEnqueueAt': now.toIso8601String(),
      // New points reopen the prompt for today.
      'promptDismissed': false,
      'batchCompleted': false,
    });
    return true;
  }

  Future<void> dismissPrompt() async {
    await _write(<String, Object?>{..._read(), 'promptDismissed': true});
  }

  Future<void> clearPromptDismissed() async {
    await _write(<String, Object?>{..._read(), 'promptDismissed': false});
  }

  Future<void> clear() async {
    await _write(<String, Object?>{
      ..._read(),
      'items': <Object?>[],
      'batchCompleted': true,
      'promptDismissed': true,
    });
  }

  Future<void> markBatchCompletedAndClear() => clear();

  /// Combined passage for `companion_mode=daily_lesson` / guided layer.
  String buildBatchPassage({int maxChars = 2400}) {
    final List<CompanionTeachQueueItem> list = items;
    if (list.isEmpty) return '';
    final StringBuffer buf = StringBuffer();
    buf.writeln('今日精讲要点（共 ${list.length} 处，学完视频与阅读后一并讲解）：');
    for (int i = 0; i < list.length; i++) {
      final CompanionTeachQueueItem item = list[i];
      buf.writeln();
      buf.writeln('【${i + 1}】${item.materialType}/${item.materialId}');
      if (item.excerpt.isNotEmpty) {
        buf.writeln(item.excerpt);
      }
      if (item.passage.isNotEmpty &&
          item.passage.trim() != item.excerpt.trim()) {
        buf.writeln(item.passage);
      }
      if (item.chinese.isNotEmpty) {
        buf.writeln(item.chinese);
      }
      if (buf.length >= maxChars) break;
    }
    final String out = buf.toString().trim();
    if (out.length <= maxChars) return out;
    return '${out.substring(0, maxChars)}…';
  }

  String buildBatchExcerpt() {
    final List<CompanionTeachQueueItem> list = items;
    if (list.isEmpty) return '';
    if (list.length == 1) return list.first.excerpt;
    return '今日 ${list.length} 个知识点';
  }
}

/// Load / persist [CompanionTeachPolicy] — same key as [companionBallProvider].
class CompanionTeachPolicyStore {
  CompanionTeachPolicyStore._();

  static CompanionTeachPolicy? _memory;

  /// Sync snapshot (may be stale until [loadAsync] / ball hydrate).
  static CompanionTeachPolicy load() {
    if (_memory != null) return _memory!;
    if (Hive.isBoxOpen('prefs')) {
      final String? hive =
          Hive.box<String>('prefs').get(kCompanionTeachPolicyPrefsKey);
      if (hive != null && hive.trim().isNotEmpty) {
        return CompanionTeachPolicyX.parse(hive);
      }
    }
    return CompanionTeachPolicy.off;
  }

  static Future<CompanionTeachPolicy> loadAsync() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final CompanionTeachPolicy mode = CompanionTeachPolicyX.parse(
        prefs.getString(kCompanionTeachPolicyPrefsKey),
      );
      _memory = mode;
      if (Hive.isBoxOpen('prefs')) {
        await Hive.box<String>('prefs').put(
              kCompanionTeachPolicyPrefsKey,
              mode.prefsValue,
            );
      }
      return mode;
    } catch (_) {
      return load();
    }
  }

  static Future<void> save(CompanionTeachPolicy policy) async {
    _memory = policy;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(kCompanionTeachPolicyPrefsKey, policy.prefsValue);
    } catch (_) {}
    if (Hive.isBoxOpen('prefs')) {
      await Hive.box<String>('prefs').put(
            kCompanionTeachPolicyPrefsKey,
            policy.prefsValue,
          );
    }
  }

  /// Keep Hive / memory mirror when ball controller changes mode.
  static void mirror(CompanionTeachPolicy policy) {
    _memory = policy;
    if (Hive.isBoxOpen('prefs')) {
      // ignore: discarded_futures
      Hive.box<String>('prefs').put(
            kCompanionTeachPolicyPrefsKey,
            policy.prefsValue,
          );
    }
  }
}

/// Convenience: enqueue only when current policy is 精讲.
Future<bool> enqueueJingjiangIfEnabled({
  required String account,
  required String materialType,
  required String materialId,
  required String excerpt,
  String passage = '',
  String chinese = '',
  double? timeSeconds,
  DateTime? now,
  bool force = false,
  CompanionTeachPolicy? policy,
}) async {
  final CompanionTeachPolicy resolved =
      policy ?? await CompanionTeachPolicyStore.loadAsync();
  return CompanionTeachQueueStore.forAccount(account, now).enqueueSilent(
    policy: resolved,
    materialType: materialType,
    materialId: materialId,
    excerpt: excerpt,
    passage: passage,
    chinese: chinese,
    timeSeconds: timeSeconds,
    time: now,
    force: force,
  );
}

/// Resolve account for non-Riverpod call sites (player / reader).
String companionTeachAccount() => lastStudyAccount.trim();
