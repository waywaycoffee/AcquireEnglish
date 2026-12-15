import 'dart:convert';

typedef RecordJson = Map<String, dynamic>;

/// Changes are measured against the last acknowledged list, including deletions.
/// A concurrent edit beats a deletion. Draft timestamps resolve competing edits.
List<RecordJson> mergePersonalRecords({
  required List<RecordJson> local,
  required Object? remote,
  required Object? base,
  required int limit,
  required String timestamp,
}) {
  Map<String, RecordJson> byId(Object? data) => {
    if (data is List)
      for (final row in data.whereType<Map<String, dynamic>>())
        if (row['id'] is String) row['id'] as String: row,
  };
  final old = byId(base);
  final here = byId(local);
  final there = byId(remote ?? base);
  int time(RecordJson row) => (row[timestamp] as num?)?.toInt() ?? 0;
  final merged = <RecordJson>[];
  for (final id in {...here.keys, ...there.keys}) {
    final a = here[id], b = there[id], prior = old[id];
    final RecordJson? chosen;
    if (jsonEncode(a) == jsonEncode(prior)) {
      chosen = b;
    } else if (jsonEncode(b) == jsonEncode(prior) || b == null) {
      chosen = a;
    } else if (a == null) {
      chosen = b;
    } else if (timestamp == 'createdAtMs') {
      chosen = {
        ...b,
        ...a,
        'addedToFsrs': a['addedToFsrs'] == true || b['addedToFsrs'] == true,
      };
    } else {
      chosen = time(a) > time(b) ? a : b;
    }
    if (chosen != null) merged.add(chosen);
  }
  merged.sort((a, b) => time(b).compareTo(time(a)));
  return merged.take(limit).toList();
}
