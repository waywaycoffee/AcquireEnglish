import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'cambridge_catalog.dart';
import 'reading_content.dart';

typedef _Json = Map<String, dynamic>;
int _day(DateTime d) =>
    DateTime.utc(d.year, d.month, d.day).difference(DateTime.utc(1970)).inDays;
String _month(DateTime d) => d.toIso8601String().substring(0, 7);
DateTime _date(int index) => DateTime.utc(1970, 1, 1 + index);

class ReadingAnswer {
  ReadingAnswer(this._data);
  final _Json _data;
  int get choice => _data['choice'] as int;
  bool get right => _data['right'] == true;
  int get day => _data['day'] as int;
  List<String> get evidence =>
      List<String>.from(_data['evidence'] as List<dynamic>? ?? <String>[]);
  int get elapsed => _data['seconds'] as int;
  bool get independent =>
      right && _data['help'] != true && _data['unsure'] != true;
  String get label => choice < 0
      ? '主动跳过'
      : !right
      ? '答错'
      : _data['help'] == true
      ? '提示后答对'
      : _data['unsure'] == true
      ? '答对但不确定'
      : '独立答对';
}

class ReadingSitting {
  ReadingSitting(this._data, this.pack);
  final _Json _data;
  final ReadingPack pack;
  String get month => _data['month'] as String;
  int get form => _data['form'] as int;
  List<ReadItem> get items => pack.forms[form];
  int get start => _data['start'] as int;
  int get end => _data['end'] as int;
  int? get submitted => _data['submitted'] as int?;
  bool get reviewOnly => _data['seen'] == true;
  bool get done => submitted != null;
  int remaining(DateTime now) =>
      ((end - now.millisecondsSinceEpoch).clamp(0, end - start) / 1000).ceil();
  int get seconds => ((submitted! - start) / 1000).ceil();
  List<dynamic> get answers => _data['answers'] as List<dynamic>;
  int? choice(int index) => answers[index] as int?;
  bool unsure(int index) => (_data['unsure'] as List<dynamic>)[index] == true;
  int get blanks => answers.where((Object? v) => v == null).length;
  int get skips => answers.where((Object? v) => v == -1).length;
  bool correct(int index) => choice(index) == items[index].answer;
  int get score =>
      items.indexed.where(((int, ReadItem) pair) => correct(pair.$1)).length;
  List<int> get priorities {
    final List<int> weights = List<int>.filled(pack.skills.length, 0);
    for (final (int i, ReadItem item) in items.indexed) {
      weights[item.skill] += correct(i)
          ? (unsure(i) ? 1 : 0)
          : (choice(i) == null || choice(i) == -1 ? 2 : 3);
    }
    final List<int> order = List<int>.generate(weights.length, (int i) => i)
      ..sort(
        (int a, int b) => weights[b] == weights[a]
            ? a.compareTo(b)
            : weights[b].compareTo(weights[a]),
      );
    return order.take(2).toList();
  }
}

/// Personal-only attempts. SharedPreferences updates its in-memory map before
/// returning a Future. Each mutation starts from the newest snapshot in the UI
/// isolate and writes a single versioned record, including the evidence and mark.
class ReadingStore {
  ReadingStore(
    this.prefs,
    String scope,
    this.level, {
    DateTime Function()? clock,
  }) : key = '$scope.reading.${level.name}.v1',
       clock = clock ?? DateTime.now;
  final SharedPreferences prefs;
  final String key;
  final CambridgeLevelId level;
  final DateTime Function() clock;
  ReadingPack get pack => readingPacks[level]!;
  _Json get _state => jsonDecode(prefs.getString(key) ?? '{}') as _Json;
  Future<void> _save(_Json data) async {
    if (!await prefs.setString(key, jsonEncode(data))) {
      throw StateError('未能保存阅读记录');
    }
  }

  int get today => _day(clock());
  String get month => _month(clock());
  ReadingAnswer? first(String id) {
    final _Json? data = _state['answer.$id'] as _Json?;
    return data == null ? null : ReadingAnswer(data);
  }

  // Reported raw attempts stay untouched when a learner revisits a trial.
  String get trialKey => 'trial.$month';
  bool get diagnosed => List<ReadingAnswer?>.generate(
    diagnostic.length,
    (int i) => first('d$i'),
  ).every((ReadingAnswer? a) => a != null);
  bool get skipped => _state['skipped'] == true;
  Future<void> skip() => _save(_state..['skipped'] = true);
  Future<void> select(
    String id,
    ReadItem item,
    int choice, {
    bool unsure = false,
    bool help = false,
    int seconds = 0,
    List<String> evidence = const <String>[],
  }) async {
    final _Json data = _state;
    if (data.containsKey('answer.$id') ||
        choice < -1 ||
        choice >= item.options.length) {
      return;
    }
    final RegExpMatch? review = RegExp(r'^m(\d+)\.(next|week)$').firstMatch(id);
    if (review != null) {
      final int i = int.parse(review[1]!);
      if (stage(i) != review[2] || !dueNow.contains(i)) return;
    }
    final DateTime now = clock();
    data['answer.$id'] = <String, Object>{
      'skill': item.skill,
      'choice': choice,
      'evidence': evidence,
      'help': help,
      'unsure': unsure,
      'right': choice == item.answer,
      'day': _day(now),
      'at': now.millisecondsSinceEpoch,
      'seconds': seconds,
    };
    await _save(data);
  }

  int? due(int index) {
    final ReadingAnswer? fresh = first('m$index.fresh');
    if (fresh == null || first('m$index.week') != null) return null;
    final ReadingAnswer? next = first('m$index.next');
    if (next == null) return fresh.day + 1;
    return next.day + 1 > fresh.day + 7 ? next.day + 1 : fresh.day + 7;
  }

  String dateLabel(int day) => _date(day).toIso8601String().substring(5, 10);
  String stage(int i) {
    for (final String s in <String>[
      'model',
      'change',
      'fresh',
      'next',
      'week',
    ]) {
      if (first('m$i.$s') == null) return s;
    }
    return 'done';
  }

  List<int> get dueNow => <int>[
    for (int i = 0; i < petMinis.length; i++)
      if ((due(i) ?? (today + 1)) <= today) i,
  ]..sort((int a, int b) => due(a)!.compareTo(due(b)!));
  bool stable(int i) {
    final ReadingAnswer? a = first('m$i.week') ?? first('m$i.next');
    final ReadingAnswer? b = first('m$i.week') != null
        ? first('m$i.next')
        : first('m$i.fresh');
    return a != null &&
        a.independent &&
        b != null &&
        b.independent &&
        a.day > b.day;
  }

  int? get suggested {
    if (dueNow.isNotEmpty) return dueNow.first;
    final List<int> scores = <int>[0, 0, 0];
    for (final (int i, ReadItem q) in diagnostic.indexed) {
      final ReadingAnswer? a = first('d$i');
      if (a != null && !a.independent && a.choice >= 0) scores[q.skill]++;
    }
    final List<int> available = <int>[];
    for (final (int i, PetMini m) in petMinis.indexed) {
      final ReadingAnswer? a = first('m$i.fresh');
      if (a == null) {
        if (stage(i) != 'model') return i;
        available.add(i);
      } else if (!stable(i) && !a.independent && a.choice >= 0) {
        scores[m.skill]++;
      }
    }
    available.sort((int a, int b) {
      final int n = scores[petMinis[b].skill] - scores[petMinis[a].skill];
      return n == 0 ? a.compareTo(b) : n;
    });
    return available.firstOrNull;
  }

  ReadingSitting? read(String id) {
    final _Json? data = _state['month.$id'] as _Json?;
    return data == null ? null : ReadingSitting(data, pack);
  }

  List<ReadingSitting> get history {
    final _Json data = _state;
    return <ReadingSitting>[
      for (final MapEntry<String, dynamic> entry in data.entries)
        if (entry.key.startsWith('month.'))
          ReadingSitting(entry.value as _Json, pack),
    ]..sort((ReadingSitting a, ReadingSitting b) => b.start.compareTo(a.start));
  }

  ReadingSitting? get active =>
      history.where((ReadingSitting r) => !r.done).firstOrNull;
  ReadingSitting? get current => active ?? read(month);
  int? get freshForm {
    final _Json data = _state;
    final Set<String> seen = <String>{
      for (final ReadingSitting r in history)
        for (final ReadItem q in r.items) q.material,
      ...List<String>.from(data['seen'] as List<dynamic>? ?? <Object?>[]),
    };
    final int i = pack.forms.indexWhere(
      (List<ReadItem> f) => f.every((ReadItem q) => !seen.contains(q.material)),
    );
    return i < 0 ? null : i;
  }

  Future<void> seenDuring(String id) async {
    final _Json data = _state;
    final ReadingSitting sitting = ReadingSitting(
      data['month.$id'] as _Json,
      pack,
    );
    if (sitting.done || sitting.remaining(clock()) == 0) return;
    sitting._data['seen'] = true;
    await _save(data);
  }

  Future<void> markSeen(ReadItem item) {
    final _Json data = _state;
    final List<String> seen = List<String>.from(
      data['seen'] as List<dynamic>? ?? <Object?>[],
    );
    return _save(data..['seen'] = <String>{...seen, item.material}.toList());
  }

  Future<ReadingSitting?> start() async {
    final ReadingSitting? existing = current;
    if (existing != null) return settle(existing.month);
    final int? f = freshForm;
    if (f == null) return null;
    final DateTime now = clock();
    final String id = _month(now);
    final _Json data = _state;
    final int n = pack.forms[f].length;
    data['month.$id'] = <String, Object>{
      'month': id,
      'form': f,
      'start': now.millisecondsSinceEpoch,
      'end': now.add(Duration(minutes: pack.minutes)).millisecondsSinceEpoch,
      'answers': List<int?>.filled(n, null),
      'unsure': List<bool>.filled(n, false),
    };
    await _save(data);
    return read(id);
  }

  Future<ReadingSitting> settle(
    String id, {
    bool submit = false,
    int? index,
    int? choice,
    bool unsure = false,
  }) async {
    final _Json data = _state;
    final ReadingSitting r = ReadingSitting(data['month.$id'] as _Json, pack);
    if (r.done) return r;
    final int now = clock().millisecondsSinceEpoch;
    if (now >= r.end || submit) {
      r._data['submitted'] = now.clamp(r.start, r.end);
    } else if (index != null &&
        choice != null &&
        choice >= -1 &&
        choice < r.items[index].options.length) {
      r.answers[index] = choice;
      (r._data['unsure'] as List<dynamic>)[index] = unsure;
    } else {
      return r;
    }
    await _save(data);
    return r;
  }

  String note(String id) => _state['note.$id'] as String? ?? '';
  Future<void> saveNote(String id, String text) =>
      _save(_state..['note.$id'] = text);
}
