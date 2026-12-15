import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../domain/book_lesson.dart';
import '../domain/book_lesson_plan.dart';
import '../domain/companion_review.dart';

enum ReadingOutcome { independent, helped, incorrect, completed }

const int _wordLimit = 192;
const int _eventLimit = 256;
const int _lessonLimit = 96;
const int _recentLimit = 6;

final RegExp _validWord = RegExp(r"^[a-z]+(?:['-][a-z]+)*$");
final RegExp _digest = RegExp(r'^[0-9a-f]{32}$');
String _key(List<String> parts) => companionKey(parts).substring(0, 32);
String _normalize(String word) {
  final String value = word.trim().toLowerCase().replaceAll('’', "'");
  if (value.length < 2 || value.length > 32 || !_validWord.hasMatch(value)) {
    return '';
  }
  return value;
}

/// The intervals only select an old word for a reading activity. They never
/// reschedule a real review card or submit an FSRS grade.
class _Word {
  const _Word(this.time, this.streak, this.missed, this.lesson);

  // A first independent success earns a one-day pause. A miss or request for
  // help makes the word eligible whenever it next appears in a book.
  static const List<int> _days = <int>[0, 1, 3, 7, 14, 30, 60];
  final int time;
  final int streak;
  final bool missed;
  final String lesson;

  int get due => time + _days[streak] * Duration.millisecondsPerDay;

  List<Object> encode() => <Object>[time, streak, missed, lesson];

  static _Word? decode(Object? value) {
    if (value case [
      final int time,
      final int streak,
      final bool missed,
      final String lesson,
    ]) {
      if (time >= 0 &&
          time < 8640000000000000 &&
          streak >= 0 &&
          streak < _days.length &&
          _digest.hasMatch(lesson)) {
        return _Word(time, streak, missed, lesson);
      }
    }
    return null;
  }
}

/// A read-only snapshot for one account. Only the caller's supplied material
/// can activate a word in a teacher prompt.
class ReadingProfile {
  const ReadingProfile.empty()
    : completedLessons = 0,
      _now = 0,
      _words = const <String, _Word>{},
      _recent = const <bool>[],
      _lessons = const <String>[],
      _events = const <String>[];

  ReadingProfile._(
    this.completedLessons,
    this._now,
    this._words,
    this._recent,
    this._lessons,
    this._events,
  );

  factory ReadingProfile._decode(String? raw, int now) {
    if (raw == null || raw.length > 50000) return const ReadingProfile.empty();
    final Object? value = jsonDecode(raw);
    if (value is! Map<String, dynamic>) return const ReadingProfile.empty();

    final Map<String, _Word> words = <String, _Word>{};
    if (value['words'] case final Map<String, dynamic> entries) {
      for (final MapEntry<String, dynamic> e in entries.entries.take(
        _wordLimit,
      )) {
        final _Word? word = _Word.decode(e.value);
        if (word != null && _normalize(e.key) == e.key && e.key.isNotEmpty) {
          words[e.key] = word;
        }
      }
    }
    List<String> ids(Object? list, int limit) => list is List<Object?>
        ? list.whereType<String>().where(_digest.hasMatch).take(limit).toList()
        : <String>[];
    final Object? recent = value['recent'];
    final Object? count = value['completed'];
    return ReadingProfile._(
      count is int && count >= 0 ? count : 0,
      now,
      words,
      recent is List<Object?>
          ? recent.whereType<bool>().take(_recentLimit).toList()
          : <bool>[],
      ids(value['lessons'], _lessonLimit),
      ids(value['events'], _eventLimit),
    );
  }

  final int completedLessons;
  final int _now;
  final Map<String, _Word> _words;
  final List<bool> _recent;
  final List<String> _lessons;
  final List<String> _events;

  bool get needsHints {
    final int count = _recent.where((bool needsHelp) => needsHelp).length;
    return count >= 2 && count * 2 >= _recent.length;
  }

  // Prioritize mistakes, then assisted attempts, then successful words that
  // have reached their next interval. Older due words win ties.
  List<String> _rank(bool Function(_Word) keep) {
    return _words.keys.where((String word) => keep(_words[word]!)).toList()
      ..sort((String a, String b) {
        final _Word left = _words[a]!;
        final _Word right = _words[b]!;
        if (left.missed != right.missed) return left.missed ? -1 : 1;
        final int stage = left.streak.compareTo(right.streak);
        if (stage != 0) return stage;
        final int time = left.due.compareTo(right.due);
        return time != 0 ? time : a.compareTo(b);
      });
  }

  List<String> get weakWords => _rank((_Word w) => w.streak == 0);

  // Old book snapshots predate the cross-book schedule. Once a word has
  // a schedule, it must not be reintroduced early by a stale snapshot.
  bool hasSchedule(String word) => _words.containsKey(_normalize(word));

  List<String> reviewWords(Iterable<String> pages, {int limit = 8}) {
    if (limit <= 0 || _words.isEmpty) return const <String>[];
    final List<String> due = _rank((_Word w) => w.streak == 0 || w.due <= _now);
    if (due.isEmpty) return const <String>[];
    final Set<String> eligible = due.toSet();
    final Set<String> present = <String>{};
    for (final String page in pages) {
      for (final String token in companionWords(page)) {
        final String word = _normalize(token);
        if (eligible.contains(word)) present.add(word);
      }
      if (present.length == due.length) break;
    }
    return due.where(present.contains).take(limit).toList();
  }

  String tutorContext(Iterable<String> pages) {
    final List<String> review = reviewWords(pages, limit: 2);
    return <String>[
      if (needsHints)
        '孩子近期常需要提示，卡住时先给一个短线索或句首，等孩子自己接下去。'
      else if (_recent.length >= 3 && !_recent.reversed.take(3).contains(true))
        '孩子近期能独立回答，先听孩子说完，再视需要提示。',
      if (review.isNotEmpty)
        '本页可结合原句复习 ${review.join('、')}。只在话题相关时自然带到，不替孩子说出答案。',
    ].join(' ');
  }

  String _encode() => jsonEncode(<String, Object>{
    'completed': completedLessons,
    'lessons': _lessons,
    'events': _events,
    'recent': _recent,
    'words': <String, List<Object>>{
      for (final MapEntry<String, _Word> e in _words.entries)
        e.key: e.value.encode(),
    },
  });

  ReadingProfile _record(
    String lesson,
    String event,
    String word,
    ReadingOutcome outcome,
    int now,
  ) {
    if (_lessons.contains(lesson)) return this;
    if (outcome == ReadingOutcome.completed) {
      return ReadingProfile._(
        completedLessons + 1,
        now,
        _words,
        _recent,
        <String>[lesson, ..._lessons.take(_lessonLimit - 1)],
        _events,
      );
    }
    if (word.isEmpty) return this;
    final _Word? previous = _words[word];
    final bool independent = outcome == ReadingOutcome.independent;
    final bool repeated = _events.contains(event);
    // An explicit miss following a hint changes the reason to review. This
    // is still a single attempt. A retry must never undo either observation.
    if (repeated &&
        !(outcome == ReadingOutcome.incorrect &&
            previous?.lesson == lesson &&
            previous?.streak == 0 &&
            previous?.missed == false)) {
      return this;
    }
    if (previous != null &&
        previous.lesson == lesson &&
        (independent || previous.missed)) {
      return this;
    }
    final int oldStreak = previous?.streak ?? 0;
    final bool ready = previous == null || previous.due <= now;
    final int streak = !independent
        ? 0
        : ready && oldStreak < _Word._days.length - 1
        ? oldStreak + 1
        : oldStreak;
    final _Word next = independent && !ready && oldStreak > 0
        ? previous
        : _Word(now, streak, outcome == ReadingOutcome.incorrect, lesson);
    final Map<String, _Word> words = <String, _Word>{..._words}..remove(word);
    if (words.length >= _wordLimit) words.remove(words.keys.first);
    words[word] = next;
    return ReadingProfile._(
      completedLessons,
      now,
      words,
      repeated
          ? _recent
          : <bool>[
              ..._recent.skip(_recent.length == _recentLimit ? 1 : 0),
              !independent,
            ],
      _lessons,
      repeated ? _events : <String>[event, ..._events.take(_eventLimit - 1)],
    );
  }
}

/// Per-account memory across books. IDs are digests; the only stored text is
/// normalized, single-word learning targets chosen from the reading material.
class ReadingLearningMemory {
  ReadingLearningMemory({
    required String scope,
    SharedPreferencesAsync? prefs,
    DateTime Function()? clock,
  }) : _prefs = prefs,
       _clock = clock ?? DateTime.now,
       _storage = scope.trim().isEmpty
           ? ''
           : 'reading.learning.v1.${companionKey(<String>[scope])}';

  final SharedPreferencesAsync? _prefs;
  final DateTime Function() _clock;
  final String _storage;

  // Read-modify-write must be serialized even when a new route owns a different
  // instance of this store. A failed write must release the next reader.
  static final Map<String, Completer<void>> _pending =
      <String, Completer<void>>{};

  Future<T> _serial<T>(
    Future<T> Function(SharedPreferencesAsync) action,
  ) async {
    final Completer<void>? previous = _pending[_storage];
    final Completer<void> gate = Completer<void>();
    _pending[_storage] = gate;
    try {
      if (previous != null) await previous.future;
      return await action(_prefs ?? SharedPreferencesAsync());
    } finally {
      if (identical(_pending[_storage], gate)) _pending.remove(_storage);
      gate.complete();
    }
  }

  Future<ReadingProfile> _read(SharedPreferencesAsync prefs) async {
    try {
      return ReadingProfile._decode(
        await prefs.getString(_storage),
        _clock().millisecondsSinceEpoch,
      );
    } on FormatException {
      return const ReadingProfile.empty();
      // SharedPreferencesAsync.getString can throw on an unexpected value type.
      // ignore: avoid_catching_errors
    } on TypeError {
      return const ReadingProfile.empty();
    }
  }

  Future<ReadingProfile> load() async {
    if (_storage.isEmpty) return const ReadingProfile.empty();
    try {
      return await _serial(_read);
    } on Exception {
      return const ReadingProfile.empty();
      // No SharedPreferencesAsync platform implementation in some widget tests.
      // ignore: avoid_catching_errors
    } on StateError {
      return const ReadingProfile.empty();
    }
  }

  Future<void> clear() async {
    if (_storage.isNotEmpty) {
      await _serial((SharedPreferencesAsync prefs) => prefs.remove(_storage));
    }
  }

  /// [word] must be the material's target, never an utterance. Use the same
  /// [taskId] for every retry; when omitted, the word itself identifies a task.
  Future<ReadingProfile> record({
    required String lessonId,
    required ReadingOutcome outcome,
    String word = '',
    String taskId = '',
  }) async {
    if (_storage.isEmpty || lessonId.trim().isEmpty) return load();
    final String target = _normalize(word);
    if (outcome != ReadingOutcome.completed && target.isEmpty) return load();
    final String lesson = _key(<String>[lessonId]);
    final String task = taskId.isEmpty ? target : taskId;
    final String event = _key(<String>[lesson, task]);
    return _serial((SharedPreferencesAsync prefs) async {
      final ReadingProfile current = await _read(prefs);
      final ReadingProfile next = current._record(
        lesson,
        event,
        target,
        outcome,
        _clock().millisecondsSinceEpoch,
      );
      if (!identical(next, current)) {
        await prefs.setString(_storage, next._encode());
      }
      return next;
    });
  }

  /// Capture the synchronous change before another turn can mutate [lesson].
  /// No transcript, prompt or identifying text is needed for this decision.
  Future<ReadingProfile> recordTurn({
    required String lessonId,
    required Map<String, dynamic> before,
    required BookLesson lesson,
  }) {
    if (before['round'] != lesson.round || before['done'] != false) {
      return load();
    }
    if (lesson.finished) {
      return record(lessonId: lessonId, outcome: ReadingOutcome.completed);
    }
    final Object? stage = before['stage'];
    final Object? help = before['help'];
    final Object? misses = before['misses'];
    if (help is! int || misses is! int) return load();
    if (stage == LessonStage.quiz.name) {
      final Object? index = before['index'];
      final Object? attempts = before['attempts'];
      final Object? correct = before['correct'];
      if (index is! int ||
          index < 0 ||
          index >= lesson.plan.checks.length ||
          attempts is! int ||
          correct is! int ||
          misses != 0) {
        return load();
      }
      final BookCheck check = lesson.plan.checks[index];
      final ReadingOutcome result;
      if (lesson.attempts == attempts + 1 && lesson.mistake?.check == check) {
        result = ReadingOutcome.incorrect;
      } else if (lesson.attempts == attempts + 1 &&
          lesson.correct == correct + 1) {
        result = help > 0 || before['reduced'] == true
            ? ReadingOutcome.helped
            : ReadingOutcome.independent;
      } else if (lesson.demonstrated == check ||
          (lesson.index == index && lesson.help > help)) {
        result = ReadingOutcome.helped;
      } else {
        return load();
      }
      return record(
        lessonId: lessonId,
        taskId: 'quiz:$index',
        word: check.word,
        outcome: result,
      );
    }
    // A book line repeated after modelling, or an open-ended utterance, is
    // never evidence of independent recall. Only record a new need for help.
    if ((stage == LessonStage.story.name || stage == LessonStage.words.name) &&
        lesson.stage.name == stage &&
        lesson.scene == before['scene'] &&
        lesson.vocab == before['vocab'] &&
        lesson.help > help) {
      return record(
        lessonId: lessonId,
        taskId: '$stage:${lesson.scene}:${lesson.vocab}',
        word: lesson.target.word,
        outcome: ReadingOutcome.helped,
      );
    }
    return load();
  }
}
