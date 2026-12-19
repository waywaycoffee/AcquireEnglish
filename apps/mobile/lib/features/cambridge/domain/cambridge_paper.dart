import 'dart:convert';

import 'cambridge_catalog.dart';

String normalizeExamAnswer(String s) =>
    s.trim().toLowerCase().replaceAll('’', "'").replaceAll(RegExp(r'\s+'), ' ');

class ExamQuestion {
  ExamQuestion(Map<dynamic, dynamic> data, int mode) {
    String field(String key) =>
        data[key] is String ? (data[key] as String).trim() : '';
    stem = field('stem');
    explanation = field('explanation');
    evidence = field('evidence');
    distractors = field('distractors');
    final choices = data['options'];
    if (mode > 0 &&
        choices is List &&
        choices.length == mode &&
        choices.every((x) => x is String && x.trim().isNotEmpty)) {
      options = choices.cast<String>();
    }
    final track = data['audioTrack'],
        start = data['startMs'],
        end = data['endMs'];
    if (track is int &&
        track >= 0 &&
        start is int &&
        start >= 0 &&
        end is int &&
        end > start &&
        end <= 7200000) {
      clip = (track, start, end);
    }
  }
  late final String stem, explanation, evidence, distractors;
  List<String> options = const [];
  (int, int, int)? clip;
}

class PaperSection {
  PaperSection(
    this.title,
    this.tip,
    this.mode,
    this.pages,
    this.keys,
    this.start, {
    this.passage = '',
    this.questions = const [],
  });
  final String title, tip, passage;
  final List<ExamQuestion> questions;
  // 0: gap, positive: number of choices, -1: writing, -2: speaking.
  final int mode, start;
  final List<String> pages, keys;
  bool get objective => mode >= 0;
  bool accepts(int i, String input) =>
      objective &&
      input.trim().isNotEmpty &&
      keys[i]
          .split('/')
          .map(normalizeExamAnswer)
          .contains(normalizeExamAnswer(input));
}

class PracticePaper {
  PracticePaper(
    this.id,
    this.title,
    this.minutes,
    this.sections,
    this.audio,
    this.script,
  );
  final String id, title;
  final int minutes;
  final List<PaperSection> sections;
  final List<String> audio, script;
  int get count => sections.fold<int>(0, (n, p) => n + p.keys.length);
  String get storageKey => 'cambridge.attempt.v1.$id';
  List<int> errors(List<String> answers) => [
    for (final p in sections)
      if (p.objective)
        for (var i = 0; i < p.keys.length; i++)
          if (!p.accepts(i, answers[p.start + i])) p.start + i,
  ];
  int get objectiveCount => sections
      .where((p) => p.objective)
      .fold<int>(0, (n, p) => n + p.keys.length);
}

class ExamSet {
  ExamSet(this.name, this.papers);
  final String name;
  final List<PracticePaper> papers;
}

List<ExamSet> parseExams(String raw, CambridgeLevel level) {
  final data = jsonDecode(raw) as Map<String, dynamic>;
  if (data['schema'] != 1 || data['level'] != level.id.name)
    throw const FormatException();
  final ids = <String>{};
  List<String> strings(dynamic v) =>
      (v as List<dynamic>).cast<String>().toList();
  List<String> media(dynamic v, String ext) {
    final paths = strings(v);
    if (paths.any(
      (p) =>
          !RegExp(r'^[a-f0-9]{64}\.(jpg|mp3)$').hasMatch(p) || !p.endsWith(ext),
    ))
      throw const FormatException();
    return paths;
  }

  final result = <ExamSet>[];
  for (final entry
      in (data['sets'] as List<dynamic>).cast<Map<String, dynamic>>()) {
    final name = entry['name'] as String;
    final code = entry['id'] as String;
    if (!ids.add(code) || !code.startsWith(level.id.name))
      throw const FormatException();
    final papers = <PracticePaper>[];
    final rows = (entry['papers'] as List<dynamic>)
        .cast<Map<String, dynamic>>();
    if (rows.length != level.papers.length) throw const FormatException();
    for (final (i, row) in rows.indexed) {
      final paper = level.papers[i];
      final parts = <PaperSection>[];
      var start = 0;
      final sections = (row['sections'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      if (sections.length != paper.parts.length) throw const FormatException();
      for (final (j, part) in sections.indexed) {
        final spec = paper.parts[j];
        final mode = part['mode'] as int;
        final keys = strings(part['keys']);
        final pages = media(part['pages'], 'jpg');
        if (keys.length != (spec.questions == 0 ? 1 : spec.questions) ||
            keys.any((s) => s.trim().isEmpty) ||
            mode < -2 ||
            mode > 8 ||
            (mode == -1) != (spec.focus == CambridgeFocus.writing) ||
            (mode == -2) != (spec.focus == CambridgeFocus.speaking) ||
            (mode != -2 && pages.isEmpty))
          throw const FormatException();
        final questions = part['questions'];
        parts.add(
          PaperSection(
            spec.title,
            spec.detail,
            mode,
            pages,
            keys,
            start,
            passage: part['passage'] is String ? part['passage'] as String : '',
            questions:
                questions is List &&
                    questions.length == keys.length &&
                    questions.every((q) => q is Map)
                ? [for (final q in questions) ExamQuestion(q as Map, mode)]
                : const [],
          ),
        );
        start += keys.length;
      }
      final minutes = row['minutes'] as int;
      final audio = media(row['audio'], 'mp3');
      if (minutes <= 0 ||
          minutes > 120 ||
          (paper.parts.first.focus == CambridgeFocus.listening) !=
              audio.isNotEmpty)
        throw const FormatException();
      papers.add(
        PracticePaper(
          '$code.$i',
          paper.title,
          minutes,
          parts,
          audio,
          media(row['script'], 'jpg'),
        ),
      );
    }
    result.add(ExamSet(name, papers));
  }
  if (result.isEmpty) throw const FormatException();
  return result;
}

class PaperResult {
  PaperResult(this.answers, this.deadline, this.done);
  final List<String> answers;
  final int deadline;
  final bool done;
  String encode() =>
      jsonEncode({'answers': answers, 'deadline': deadline, 'done': done});
  static PaperResult? read(String? raw, PracticePaper paper) {
    if (raw == null) return null;
    try {
      final data = jsonDecode(raw) as Map<String, dynamic>;
      final answers = (data['answers'] as List<dynamic>)
          .cast<String>()
          .toList();
      if (answers.length != paper.count) return null;
      return PaperResult(
        answers,
        data['deadline'] as int,
        (data['done'] as bool) ||
            (data['deadline'] as int) <= DateTime.now().millisecondsSinceEpoch,
      );
    } catch (_) {
      return null;
    }
  }
}
