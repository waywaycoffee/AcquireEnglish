import 'book_lesson_plan.dart';
import 'tap_story_text.dart' show usablePageText;

/// Validates an entire offline pack before any of its text becomes speakable.
/// A missing or incompatible pack leaves the local planner in charge.
final class PreparedBookLesson {
  const PreparedBookLesson._(
    this.fingerprint,
    this.genre,
    this._goals,
    this._scenes,
    this._checks,
    this._reflection,
  );

  final String fingerprint;
  final String genre;
  final List<LessonText> _goals;
  final List<BookPrompt> _scenes;
  final List<BookCheck> _checks;
  final LessonText _reflection;

  List<String> get keywords {
    final Set<String> seen = <String>{};
    return <String>[
      for (final BookPrompt scene in _scenes)
        if (seen.add(_normalize(scene.word))) scene.word,
    ];
  }

  List<String> goals({required bool chineseTeacher}) => <String>[
    for (final LessonText goal in _goals)
      if (chineseTeacher) goal.zh else goal.en,
  ];

  static PreparedBookLesson? tryParse(
    Object? raw, {
    required String bookId,
    required List<String> pages,
  }) {
    try {
      final Map<String, Object?> data = _object(raw);
      if (data['version'] is! int ||
          data['version'] != 1 ||
          bookId.isEmpty ||
          data['book_id'] != bookId ||
          data['page_count'] is! int ||
          data['page_count'] != pages.length) {
        return null;
      }
      final String fingerprint = _text(data['fingerprint'], 64);
      final String genre = _text(data['genre'], 20);
      if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(fingerprint) ||
          !const <String>{
            'story',
            'sequence',
            'biography',
            'information',
          }.contains(genre)) {
        return null;
      }
      final List<LessonText> goals = _list(
        data['goals'],
        1,
        5,
      ).map((Object? g) => _pair(_object(g))).toList();
      final Set<String> questions = <String>{};
      LessonText question(_Data item, [String? key]) {
        final LessonText q = _pair(item, key);
        for (final String line in <String>[q.en, q.zh]) {
          if (!questions.add(_normalize(line))) throw const FormatException();
        }
        return q;
      }

      final LessonText reflection = question(_object(data['reflection']));
      final List<BookCheck> checks = <BookCheck>[];
      for (final Object? rawCheck in _list(data['checks'], 0, 8)) {
        final Map<String, Object?> item = _object(rawCheck);
        final ({String line, int page, String word}) source = _source(
          item,
          'evidence',
          pages,
        );
        final List<String> options = _list(
          item['options'],
          2,
          4,
        ).map((Object? o) => _text(o, 80)).toList();
        final Object? correct = item['correct_index'];
        final Set<String> keys = options.map(_normalize).toSet();
        if (correct is! int ||
            correct < 0 ||
            correct >= options.length ||
            keys.length != options.length ||
            keys.contains('')) {
          return null;
        }
        if (!_contains(source.line, options[correct]) ||
            options.where((String o) => _contains(source.line, o)).length !=
                1) {
          return null;
        }
        final LessonText q = question(item, 'question');
        // A target such as “read” can occur in the instruction “Which
        // word did we read?”. Check the actual cloze after the instruction.
        if (_contains(
              q.en.split('Which word did we read?').last,
              options[correct],
            ) ||
            _contains(q.zh, options[correct])) {
          return null;
        }
        checks.add(
          BookCheck(
            question: q.en,
            questionZh: q.zh,
            explanation: _pair(item, 'explain'),
            options: List<String>.unmodifiable(options),
            correctIndex: correct,
            evidence: source.line,
            word: source.word,
            pageIndex: source.page,
          ),
        );
      }
      final List<BookPrompt> scenes = <BookPrompt>[];
      for (final Object? rawScene in _list(data['scenes'], 1, 8)) {
        final Map<String, Object?> item = _object(rawScene);
        final ({String line, int page, String word}) source = _source(
          item,
          'sentence',
          pages,
        );
        final LessonText q = question(item, 'question');
        final LessonText hint = _pair(item, 'hint');
        final LessonText follow = _pair(item, 'follow_up');
        final String model = _text(item['model'], 200);
        if (_normalize(model) != _normalize(source.line)) return null;
        final String? answer = item['answer'] == null
            ? null
            : _text(item['answer'], 48);
        if (answer != null &&
            (!_contains(source.line, answer) ||
                _contains(q.en, answer) ||
                _contains(q.zh, answer) ||
                _contains(hint.zh, answer) ||
                _contains(hint.en, answer))) {
          return null;
        }
        // Only known foils for this exact fact are safe to mark as wrong.
        final Set<String> foils = <String>{
          if (answer != null)
            for (final BookCheck c in checks)
              if (c.pageIndex == source.page &&
                  _normalize(c.evidence) == _normalize(source.line) &&
                  _normalize(c.options[c.correctIndex]) == _normalize(answer))
                ...c.options.where((String o) => !_contains(source.line, o)),
        };
        scenes.add(
          BookPrompt(
            question: q.en,
            hint: hint.en,
            model: model,
            word: source.word,
            sentence: source.line,
            pageIndex: source.page,
            shortAnswer: answer,
            alternatives: List<String>.unmodifiable(foils),
            teaching: (
              kind: _text(item['kind'], 32),
              questionZh: q.zh,
              hintZh: hint.zh,
              explanation: _pair(item, 'explain'),
              followUp: follow,
            ),
          ),
        );
      }
      // Follow-ups can share a template between scenes. Never repeat the
      // exact opening question, check or reflection in the follow-up slot.
      for (final BookPrompt s in scenes) {
        final LessonText follow = s.teaching!.followUp;
        if (questions.contains(_normalize(follow.en)) ||
            questions.contains(_normalize(follow.zh))) {
          return null;
        }
      }
      scenes.sort(
        (BookPrompt a, BookPrompt b) => a.pageIndex.compareTo(b.pageIndex),
      );
      return PreparedBookLesson._(
        fingerprint,
        genre,
        goals,
        scenes,
        checks,
        reflection,
      );
    } on FormatException {
      return null;
    }
  }

  /// Keep a stable page order, rotate the interior on rereads, and reserve
  /// space for the learner's last missed word even if its scene wasn't sampled.
  BookLessonPlan build({
    required int minutes,
    required int variation,
    required List<String> reviewWords,
  }) {
    final (int sceneCount, int checkCount) = switch (minutes) {
      <= 5 => (2, 1),
      <= 10 => (4, 3),
      <= 15 => (6, 5),
      _ => (8, 8),
    };
    final List<BookPrompt> scenes = <BookPrompt>[];
    final int count = _scenes.length.clamp(1, sceneCount);
    for (int i = 0; i < count; i++) {
      if (i == 0 || i == count - 1) {
        scenes.add(i == 0 ? _scenes.first : _scenes.last);
      } else {
        final int from = 1 + (i - 1) * (_scenes.length - 2) ~/ (count - 2);
        final int end = 1 + i * (_scenes.length - 2) ~/ (count - 2);
        // Use the strongest evidence in each interval on a first read.
        // Rotate from that choice on later visits without moving endpoints.
        int start = from;
        for (int j = from; j < end; j++) {
          final String? kind = _scenes[j].teaching?.kind;
          if (kind == 'cause' || kind == 'time' || kind == 'feeling') {
            start = j;
            break;
          }
        }
        scenes.add(_scenes[from + (start - from + variation) % (end - from)]);
      }
    }
    final Set<String> weak = reviewWords.map(_normalize).toSet();
    final List<BookCheck> ordered = List<BookCheck>.generate(
      _checks.length,
      (int i) => _checks[(i + variation) % _checks.length],
    );
    final Set<int> covered = scenes.map((BookPrompt s) => s.pageIndex).toSet();
    final List<BookCheck> checks = <BookCheck>[
      // A due word can have its own review page. Otherwise quiz only pages
      // this learner actually visited in the shortened lesson.
      for (final BookCheck c in ordered)
        if (weak.contains(_normalize(c.word))) c,
      for (final BookCheck c in ordered)
        if (!weak.contains(_normalize(c.word)) && covered.contains(c.pageIndex))
          c,
    ].take(checkCount).toList();
    BookPrompt? review = _scenes
        .where((BookPrompt s) => weak.contains(_normalize(s.word)))
        .firstOrNull;
    if (review == null &&
        checks.isNotEmpty &&
        weak.contains(_normalize(checks.first.word))) {
      final BookCheck c = checks.first;
      review = BookPrompt(
        question: c.question,
        hint: '',
        model: c.evidence,
        word: c.word,
        sentence: c.evidence,
        pageIndex: c.pageIndex,
      );
    }
    return BookLessonPlan(
      scenes: List<BookPrompt>.unmodifiable(scenes),
      checks: List<BookCheck>.unmodifiable(checks),
      review: review,
      reflection: _reflection,
      wordLimit: minutes <= 5 ? 1 : 2,
    );
  }
}

typedef _Data = Map<String, Object?>;
_Data _object(Object? v) => v is _Data ? v : throw const FormatException();
List<Object?> _list(Object? v, int min, int max) =>
    v is List<Object?> && v.length >= min && v.length <= max
    ? v
    : throw const FormatException();
String _text(Object? v, int max) {
  if (v is! String ||
      v.length > max ||
      v.trim().isEmpty ||
      RegExp(r'[\x00-\x1f<>]').hasMatch(v)) {
    throw const FormatException();
  }
  return v.trim();
}

LessonText _pair(_Data data, [String? key]) {
  final String en = _text(data[key ?? 'en'], 280);
  final String zh = _text(data[key == null ? 'zh' : '${key}_zh'], 240);
  if (!RegExp('[a-zA-Z]').hasMatch(en) || !RegExp('[一-龥]').hasMatch(zh)) {
    throw const FormatException();
  }
  return (en: en, zh: zh);
}

String _normalize(String v) =>
    v.toLowerCase().replaceAll(RegExp('[^a-z0-9一-龥]+'), ' ').trim();
bool _contains(String text, String token) =>
    _normalize(token).isNotEmpty &&
    ' ${_normalize(text)} '.contains(' ${_normalize(token)} ');
({int page, String line, String word}) _source(
  _Data data,
  String key,
  List<String> pages,
) {
  final Object? page = data['page'];
  final String line = _text(data[key], 200);
  final String word = _text(data['word'], 48);
  if (page is! int ||
      page < 0 ||
      page >= pages.length ||
      !usablePageText(line) ||
      !_contains(pages[page], line) ||
      !_contains(line, word)) {
    throw const FormatException();
  }
  return (page: page, line: line, word: word);
}
