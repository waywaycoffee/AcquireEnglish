import 'dart:convert';

import 'package:flutter/services.dart';

class LineGloss {
  const LineGloss({
    required this.word,
    required this.pos,
    required this.cefr,
    required this.gloss,
  });

  final String word;
  final String pos;
  final String cefr;
  final String gloss;
}

class LineCueRange {
  const LineCueRange({
    required this.start,
    required this.end,
    required this.patternId,
  });

  final int start;
  final int end;
  final String patternId;

  bool covers(int tokenStart, int tokenEnd) =>
      tokenStart < end && tokenEnd > start;
}

class LineTransform {
  const LineTransform({
    required this.method,
    required this.from,
    required this.to,
    required this.prompt,
    required this.answer,
  });

  final String method;
  final String from;
  final String to;
  final String prompt;
  final String answer;
}

class LinePattern {
  const LinePattern({
    required this.id,
    required this.name,
    required this.level,
    required this.cue,
    required this.minCount,
    required this.explain,
    required this.example,
    required this.transform,
  });

  final String id;
  final String name;
  final String level;
  final String cue;
  final int minCount;
  final String explain;
  final String example;
  final LineTransform transform;
}

class LinePatternHit {
  const LinePatternHit({
    required this.pattern,
    required this.ranges,
  });

  final LinePattern pattern;
  final List<LineCueRange> ranges;
}

class LineExpression {
  const LineExpression({
    required this.id,
    required this.plain,
    required this.plainZh,
    required this.upgraded,
    required this.upgradedZh,
    required this.tip,
  });

  final String id;
  final String plain;
  final String plainZh;
  final String upgraded;
  final String upgradedZh;
  final String tip;
}

class LineMatch {
  const LineMatch({
    required this.sentence,
    required this.patterns,
    required this.glosses,
  });

  final String sentence;
  final List<LinePatternHit> patterns;
  final List<LineGloss> glosses;

  LinePatternHit? get primary => patterns.isEmpty ? null : patterns.first;

  LineTransform? get quiz => primary?.pattern.transform;
}

class LineLessonCatalog {
  LineLessonCatalog({
    required this.glosses,
    required this.patterns,
    required this.expressions,
  });

  static const assetPath = 'assets/data/line_lessons.json';
  static LineLessonCatalog? _loaded;
  static Future<void>? _loading;

  final Map<String, LineGloss> glosses;
  final List<LinePattern> patterns;
  final List<LineExpression> expressions;

  static bool get isLoaded => _loaded != null;

  static LineLessonCatalog get current =>
      _loaded ??
      LineLessonCatalog(
        glosses: const <String, LineGloss>{},
        patterns: const <LinePattern>[],
        expressions: const <LineExpression>[],
      );

  static Future<void> ensureLoaded() {
    final Future<void>? pending = _loading;
    if (pending != null) return pending;
    final Future<void> loading = _read();
    _loading = loading;
    return loading;
  }

  static Future<void> _read() async {
    final String raw = await rootBundle.loadString(assetPath);
    _loaded = parse(raw);
  }

  static LineLessonCatalog parse(String raw) {
    final Object? decoded = jsonDecode(raw);
    if (decoded is! Map) {
      throw const FormatException('line lesson catalog');
    }
    final Map<String, LineGloss> glosses = <String, LineGloss>{};
    for (final Object? row in decoded['glosses'] as List? ?? const <Object?>[]) {
      if (row is! Map) continue;
      final String word = '${row['word'] ?? ''}'.trim().toLowerCase();
      if (word.isEmpty) continue;
      glosses[word] = LineGloss(
        word: word,
        pos: '${row['pos'] ?? ''}',
        cefr: '${row['cefr'] ?? ''}',
        gloss: '${row['gloss'] ?? ''}',
      );
    }
    final List<LinePattern> patterns = <LinePattern>[];
    for (final Object? row in decoded['patterns'] as List? ?? const <Object?>[]) {
      if (row is! Map) continue;
      final Object? transform = row['transform'];
      if (transform is! Map) continue;
      patterns.add(
        LinePattern(
          id: '${row['id'] ?? ''}',
          name: '${row['name'] ?? ''}',
          level: '${row['level'] ?? ''}',
          cue: '${row['cue'] ?? ''}'.trim().toLowerCase(),
          minCount: row['minCount'] is int ? row['minCount'] as int : 1,
          explain: '${row['explain'] ?? ''}',
          example: '${row['example'] ?? ''}',
          transform: LineTransform(
            method: '${transform['method'] ?? ''}',
            from: '${transform['from'] ?? ''}',
            to: '${transform['to'] ?? ''}',
            prompt: '${transform['prompt'] ?? ''}',
            answer: '${transform['answer'] ?? ''}',
          ),
        ),
      );
    }
    patterns.sort(
      (LinePattern a, LinePattern b) => b.cue.length.compareTo(a.cue.length),
    );
    final List<LineExpression> expressions = <LineExpression>[];
    for (final Object? row
        in decoded['expressions'] as List? ?? const <Object?>[]) {
      if (row is! Map) continue;
      expressions.add(
        LineExpression(
          id: '${row['id'] ?? ''}',
          plain: '${row['plain'] ?? ''}',
          plainZh: '${row['plainZh'] ?? ''}',
          upgraded: '${row['upgraded'] ?? ''}',
          upgradedZh: '${row['upgradedZh'] ?? ''}',
          tip: '${row['tip'] ?? ''}',
        ),
      );
    }
    return LineLessonCatalog(
      glosses: glosses,
      patterns: patterns,
      expressions: expressions,
    );
  }

  static String normToken(String raw) {
    final String lower = raw.toLowerCase().replaceAll('’', "'");
    return lower.replaceAll(RegExp(r"^[^a-z0-9']+|[^a-z0-9']+$"), '');
  }

  static String normAnswer(String raw) {
    final String collapsed = raw
        .trim()
        .toLowerCase()
        .replaceAll('’', "'")
        .replaceAll(RegExp(r'\s+'), ' ');
    return collapsed.replaceAll(RegExp(r'^[ .?!]+|[ .?!]+$'), '');
  }

  static bool answersMatch(String given, String expected) =>
      normAnswer(given) == normAnswer(expected);

  static bool rangesCover(List<LineCueRange> ranges, int start, int end) {
    for (final LineCueRange range in ranges) {
      if (range.covers(start, end)) return true;
    }
    return false;
  }

  List<LineCueRange> cueRanges(String text) {
    final List<LineCueRange> claimed = <LineCueRange>[];
    for (final LinePattern pattern in patterns) {
      final RegExp expression = RegExp(
        '(?<![A-Za-z])${RegExp.escape(pattern.cue)}(?![A-Za-z])',
        caseSensitive: false,
      );
      final List<LineCueRange> spans = <LineCueRange>[];
      for (final RegExpMatch match in expression.allMatches(text)) {
        final LineCueRange span = LineCueRange(
          start: match.start,
          end: match.end,
          patternId: pattern.id,
        );
        final bool overlap = claimed.any(
          (LineCueRange taken) => span.covers(taken.start, taken.end),
        );
        if (!overlap) spans.add(span);
      }
      if (spans.length < pattern.minCount) continue;
      claimed.addAll(spans);
    }
    claimed.sort(
      (LineCueRange a, LineCueRange b) => a.start.compareTo(b.start),
    );
    return claimed;
  }

  List<LineGloss> glossesIn(String text) {
    final List<LineGloss> rows = <LineGloss>[];
    final Set<String> seen = <String>{};
    for (final RegExpMatch match in RegExp("[A-Za-z0-9']+").allMatches(text)) {
      final String word = normToken(match.group(0)!);
      final LineGloss? gloss = glosses[word];
      if (gloss == null || !seen.add(word)) continue;
      rows.add(gloss);
    }
    return rows;
  }

  LineMatch matchSentence(String text) {
    final List<LineCueRange> ranges = cueRanges(text);
    final Map<String, LinePattern> byId = <String, LinePattern>{
      for (final LinePattern pattern in patterns) pattern.id: pattern,
    };
    final Map<String, List<LineCueRange>> grouped = <String, List<LineCueRange>>{};
    for (final LineCueRange range in ranges) {
      grouped.putIfAbsent(range.patternId, () => <LineCueRange>[]).add(range);
    }
    final List<LinePatternHit> hits = <LinePatternHit>[
      for (final MapEntry<String, List<LineCueRange>> entry in grouped.entries)
        if (byId[entry.key] != null)
          LinePatternHit(pattern: byId[entry.key]!, ranges: entry.value),
    ];
    return LineMatch(
      sentence: text.trim(),
      patterns: hits,
      glosses: glossesIn(text),
    );
  }

  List<LineMatch> matchPage(String text) {
    final List<String> pieces = text
        .split(RegExp(r'(?<=[.!?])\s+'))
        .map((String piece) => piece.trim())
        .where((String piece) => piece.isNotEmpty)
        .toList(growable: false);
    final List<LineMatch> hits = <LineMatch>[];
    for (final String piece in pieces.isEmpty && text.trim().isNotEmpty
        ? <String>[text.trim()]
        : pieces) {
      final LineMatch match = matchSentence(piece);
      if (match.patterns.isNotEmpty) hits.add(match);
    }
    return hits;
  }
}
