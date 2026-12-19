import 'dart:convert';
import 'cambridge_paper.dart';

class TutorMark {
  TutorMark(this.bands, this.feedback);
  final List<int> bands;
  final String feedback;
  int get total => bands.fold(0, (a, b) => a + b);
  Map<String, Object> toJson() => {'bands': bands, 'feedback': feedback};
  static TutorMark parse(String raw, int count) {
    final data = jsonDecode(
      raw
          .trim()
          .replaceFirst(RegExp(r'^```(?:json)?\s*'), '')
          .replaceFirst(RegExp(r'\s*```$'), ''),
    );
    final bands = data['bands'], feedback = data['feedback'];
    if (bands is! List ||
        bands.length != count ||
        bands.any((x) => x is! int || x < 0 || x > 5) ||
        feedback is! String ||
        feedback.trim().isEmpty)
      throw const FormatException();
    return TutorMark(bands.cast<int>(), feedback);
  }
}

class MockRun {
  MockRun(this.exam, int now)
    : started = now,
      deadline = now + exam.papers.first.minutes * 60000,
      rows = [for (final p in exam.papers) List.filled(p.count, '')];
  final ExamSet exam;
  final int started;
  final List<List<String>> rows;
  int current = 0, deadline, finished = 0, track = 0, position = 0;
  final marks = <String, TutorMark>{};
  bool get done => current == rows.length;
  PracticePaper get paper => exam.papers[current];
  int get total => exam.papers.fold(0, (n, p) => n + p.objectiveCount);
  int get right => total - errors.length;
  List<(int, int, int)> get errors => [
    for (final (i, p) in exam.papers.indexed)
      for (final (j, s) in p.sections.indexed)
        if (s.objective)
          for (var k = 0; k < s.keys.length; k++)
            if (!s.accepts(k, rows[i][s.start + k])) (i, j, s.start + k),
  ];
  void advance(int now) {
    if (done) return;
    current++;
    track = position = 0;
    if (done) {
      finished = now;
    } else {
      deadline = now + paper.minutes * 60000;
    }
  }

  void expire(int now) {
    while (!done && now >= deadline) {
      advance(deadline);
    }
  }

  String encode() => jsonEncode({
    'id': exam.papers.first.id,
    'started': started,
    'rows': rows,
    'current': current,
    'deadline': deadline,
    'finished': finished,
    'track': track,
    'position': position,
    'marks': marks,
  });
  static MockRun? read(ExamSet exam, String? raw) {
    if (raw == null) return null;
    try {
      final data = jsonDecode(raw);
      if (data['id'] != exam.papers.first.id) return null;
      final r = MockRun(exam, data['started'] as int);
      r.current = data['current'] as int;
      r.deadline = data['deadline'] as int;
      r.finished = data['finished'] as int;
      r.track = data['track'] as int;
      r.position = data['position'] as int;
      if (r.current < 0 ||
          r.current > r.rows.length ||
          r.track < 0 ||
          r.position < 0 ||
          (!r.done && r.track > r.paper.audio.length) ||
          data['rows'].length != r.rows.length)
        return null;
      for (final (i, row) in r.rows.indexed) {
        final values = (data['rows'][i] as List).cast<String>();
        if (values.length != row.length) return null;
        row.setAll(0, values);
      }
      final savedMarks = data['marks'];
      if (savedMarks is Map) {
        for (final p in exam.papers) {
          for (final s in p.sections.where((part) => !part.objective)) {
            final key = '${p.id}:${s.start}';
            if (!savedMarks.containsKey(key)) continue;
            try {
              r.marks[key] = TutorMark.parse(
                jsonEncode(savedMarks[key]),
                s.mode == -2 || p.id.startsWith('ket') ? 3 : 4,
              );
            } catch (_) {
              // A damaged AI annotation must not discard a timed answer sheet.
            }
          }
        }
      }
      return r;
    } catch (_) {
      return null;
    }
  }

  // Cambridge practice test conversion guide 210434. Use bands between
  // published anchors, never extrapolate a precise overall result.
  List<ScaleBand> get skills {
    final id = exam.papers.first.id.substring(0, 3);
    final fce = id == 'fce', ket = id == 'ket';
    final target = ket
        ? 120
        : fce
        ? 160
        : 140;
    int score(int i, List<int> parts, {List<int> twice = const []}) {
      var sum = 0;
      for (final j in parts) {
        final s = exam.papers[i].sections[j];
        for (var k = 0; k < s.keys.length; k++) {
          if (s.accepts(k, rows[i][s.start + k]))
            sum += twice.contains(j) ? 2 : 1;
        }
      }
      return sum;
    }

    final audio = exam.papers.indexWhere((p) => p.audio.isNotEmpty);
    return [
      ScaleBand(
        '阅读',
        score(
          0,
          fce
              ? [0, 4, 5, 6]
              : ket
              ? [0, 1, 2, 3, 4]
              : [0, 1, 2, 3, 4, 5],
          twice: fce ? [4, 5] : [],
        ),
        target,
        ket
            ? [13, 20, 28]
            : fce
            ? [16, 24, 37]
            : [13, 23, 29],
      ),
      if (fce)
        ScaleBand('英语运用', score(0, [1, 2, 3], twice: [3]), target, [
          11,
          18,
          24,
        ]),
      ScaleBand(
        '听力',
        score(
          audio,
          List.generate(exam.papers[audio].sections.length, (i) => i),
        ),
        target,
        ket
            ? [11, 17, 23]
            : fce
            ? [12, 18, 27]
            : [11, 18, 23],
      ),
    ];
  }
}

class ScaleBand {
  ScaleBand(this.skill, this.raw, this.target, this.anchors);
  final String skill;
  final int raw, target;
  final List<int> anchors;
  bool get meets => raw >= anchors[1];
  String get range => raw < anchors.first
      ? '低于 ${target - 20}'
      : raw < anchors[1]
      ? '${target - 20} 至 ${target - 1}'
      : raw < anchors.last
      ? '$target 至 ${target + 19}'
      : '${target + 20} 或以上';
}
