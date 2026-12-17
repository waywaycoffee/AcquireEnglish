import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:hive_ce/hive.dart';
import '../../daily_review/domain/daily_review.dart';

List<List<String>> runWords(
  Iterable<ReviewSource> sources,
  Map<String, ReviewRecord> records,
  DateTime now,
) {
  final day = reviewDayKey(now);
  final words = <String, String>{};
  for (final s in sources) {
    if (s.kind != ReviewKind.word) continue;
    final r = records[s.key];
    if (r == null ||
        ![
          r.firstLearnedAt,
          r.card.lastReview,
        ].any((t) => t != null && reviewDayKey(t.toLocal()) == day))
      continue;
    final word = s.question.trim().toLowerCase();
    final gloss = s.answer
        .replaceAll(RegExp(r'^[a-z]+\.'), '')
        .split(RegExp('[;；，,、\n]'))
        .first
        .trim();
    if (word.isEmpty || gloss.isEmpty || word == gloss.toLowerCase()) continue;
    words[word] = gloss;
  }
  return [
    for (final entry in words.entries) [entry.key, entry.value],
  ];
}

class StudyRuns {
  StudyRuns(String account)
    : key = 'study-run-v1:${sha256.convert(utf8.encode(account))}';
  final String key;
  static bool get available => Hive.isBoxOpen('prefs');
  Box<String> get box => Hive.box<String>('prefs');
  Map<String, dynamic> read() =>
      jsonDecode(box.get(key, defaultValue: '{}')!) as Map<String, dynamic>;
  int get remaining => read()['count'] as int? ?? 0;
  Future<bool> grant(String source, Iterable<String> ids, DateTime now) async {
    final keys = ids.toSet().toList()..sort();
    if (keys.isEmpty) return false;
    final event = sha256
        .convert(utf8.encode(jsonEncode([source, keys])))
        .toString();
    final state = read();
    final day = reviewDayKey(now);
    final seen = state['day'] == day
        ? List<String>.from(state['seen'] as List)
        : <String>[];
    if (seen.contains(event)) return false;
    await box.put(
      key,
      jsonEncode({
        'day': day,
        'seen': [...seen, event],
        'count': remaining + 1,
      }),
    );
    return true;
  }

  Future<bool> spend() async {
    if (remaining < 1) return false;
    await box.put(key, jsonEncode({...read(), 'count': remaining - 1}));
    return true;
  }

  Future<void> refund() =>
      box.put(key, jsonEncode({...read(), 'count': remaining + 1}));
}
