import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../words/domain/syllabus_book.dart';
import 'vocab_scene_helpers.dart';

/// Port of word-atlas `src/galaxy/layout.ts` (MIT) — spiral arms by topic.
const List<Color> kVocabGalaxyTopicColors = <Color>[
  Color(0xFFF2C46D),
  Color(0xFFEF8F6B),
  Color(0xFF8FD0C8),
  Color(0xFF9FB8FF),
  Color(0xFF9BE38F),
  Color(0xFFFF9FA8),
  Color(0xFFF7D9A8),
  Color(0xFFC6A7FF),
  Color(0xFFFFD36B),
  Color(0xFF7FC4FF),
  Color(0xFFFFB38A),
  Color(0xFF86E0B5),
  Color(0xFFD8C3A5),
  Color(0xFFB5E48C),
  Color(0xFFFFE6B0),
  Color(0xFFFF8FC3),
  Color(0xFFA8D8FF),
  Color(0xFFFFCF7A),
  Color(0xFFE0B0FF),
];

const Map<String, String> kVocabGalaxyTopicLabelsZh = <String, String>{
  'daily': '日常',
  'society': '社会',
  'thinking': '思维',
  'nature': '自然',
  'work': '工作',
  'health': '健康',
  'education': '教育',
  'emotion': '情感',
  'science': '科学',
  'travel': '旅行',
  'economy': '经济',
  'arts': '艺术',
  'technology': '科技',
  'government': '政治',
  'city': '城市',
  'environment': '环境',
  'history': '历史',
  'sport': '体育',
  'media': '媒体',
  'school': '校园',
  'food': '饮食',
  'home': '家庭',
  'social': '社交',
  'tech': '科技',
  'money': '金钱',
  'time': '时间',
  'request': '礼貌',
  'opinion': '观点',
  'other': '其他',
};

/// 0 unseen · 1 learning · 2 mastered · 3 highlighted.
typedef VocabStarState = int;

class VocabGalaxyStar {
  const VocabGalaxyStar({
    required this.word,
    required this.topicId,
    required this.topicIndex,
    required this.cefrLevel,
    required this.x,
    required this.y,
    required this.z,
    required this.seed,
    required this.color,
  });

  final String word;
  final String topicId;
  final int topicIndex;
  final int cefrLevel;
  final double x;
  final double y;
  final double z;
  final double seed;
  final Color color;
}

class VocabGalaxyLayout {
  const VocabGalaxyLayout({
    required this.stars,
    required this.topics,
    required this.topicCenters,
  });

  final List<VocabGalaxyStar> stars;
  final List<String> topics;
  final List<Offset> topicCenters;

  int get n => stars.length;
}

int _hashSeed(String id) {
  int h = 2166136261;
  for (int i = 0; i < id.length; i++) {
    h ^= id.codeUnitAt(i);
    h = (h * 16777619) & 0xFFFFFFFF;
  }
  return h == 0 ? 1 : h;
}

typedef _Rand = double Function();

int _imul(int a, int b) => (a * b) & 0xFFFFFFFF;

_Rand _rand(int seed) {
  int s = seed & 0xFFFFFFFF;
  if (s == 0) s = 1;
  return () {
    s = (s + 0x6d2b79f5) & 0xFFFFFFFF;
    int t = s;
    t = _imul(t ^ (t >> 15), t | 1);
    t ^= (t + _imul(t ^ (t >> 7), t | 61)) & 0xFFFFFFFF;
    return ((t ^ (t >> 14)) & 0xFFFFFFFF) / 4294967296.0;
  };
}

int _cefrLevel(String cefr) {
  return switch (cefr.toUpperCase()) {
    'A1' => 0,
    'A2' => 1,
    'B1' => 2,
    'B2' => 3,
    'C1' => 4,
    'C2' => 5,
    _ => 2,
  };
}

List<String> _topicsForBook(SyllabusBook book) {
  final Set<String> seen = <String>{};
  final List<String> out = <String>[];
  for (final SyllabusWord w in book.words) {
    final String t = w.topic.trim().isNotEmpty
        ? w.topic.trim().toLowerCase()
        : guessSceneId('${w.word} ${w.gloss}');
    if (seen.add(t)) out.add(t);
  }
  // Prefer canonical IELTS topic order when present.
  const List<String> preferred = <String>[
    'daily',
    'society',
    'thinking',
    'nature',
    'work',
    'health',
    'education',
    'emotion',
    'science',
    'travel',
    'economy',
    'arts',
    'technology',
    'government',
    'city',
    'environment',
    'history',
    'sport',
    'media',
  ];
  final List<String> ordered = <String>[
    for (final String t in preferred)
      if (seen.contains(t)) t,
    for (final String t in out)
      if (!preferred.contains(t)) t,
  ];
  return ordered;
}

/// Painted-star budget for 词汇星图 (slow.md P0: default load ≤120).
///
/// Exam books (高考/四级 3k–8k) are subsampled by topic with preferred
/// (mastered/learning) lemmas kept first; overflow arms stay folded into
/// this cap. Do not raise without a mid-range Release FPS/memory recheck.
const int kVocabGalaxyMaxStars = 120;

String _topicIdForWord(SyllabusWord w) {
  final String t = w.topic.trim();
  if (t.isNotEmpty) return t.toLowerCase();
  return guessSceneId('${w.word} ${w.gloss}');
}

/// Subsample [source] to [maxStars], spreading across topics and preferring
/// [preferredLemmas] (normalized lowercase) so learning/mastered stars stay.
@visibleForTesting
List<SyllabusWord> selectVocabGalaxyWords(
  List<SyllabusWord> source, {
  int maxStars = kVocabGalaxyMaxStars,
  Set<String> preferredLemmas = const <String>{},
}) {
  if (source.length <= maxStars) return source;
  if (maxStars <= 0) return const <SyllabusWord>[];

  final Map<String, List<SyllabusWord>> byTopic = <String, List<SyllabusWord>>{};
  for (final SyllabusWord w in source) {
    byTopic.putIfAbsent(_topicIdForWord(w), () => <SyllabusWord>[]).add(w);
  }
  final List<String> topicIds = byTopic.keys.toList()..sort();
  for (final String tid in topicIds) {
    final List<SyllabusWord> bucket = byTopic[tid]!;
    bucket.sort((SyllabusWord a, SyllabusWord b) {
      final bool ap = preferredLemmas.contains(a.word.trim().toLowerCase());
      final bool bp = preferredLemmas.contains(b.word.trim().toLowerCase());
      if (ap != bp) return ap ? -1 : 1;
      return a.word.compareTo(b.word);
    });
  }

  final int arms = math.max(topicIds.length, 1);
  final int base = maxStars ~/ arms;
  final int rem = maxStars % arms;
  final List<SyllabusWord> selected = <SyllabusWord>[];
  final Set<String> used = <String>{};

  void takeFrom(String tid, int n) {
    if (n <= 0) return;
    final List<SyllabusWord> bucket = byTopic[tid]!;
    int taken = 0;
    for (final SyllabusWord w in bucket) {
      if (taken >= n) break;
      final String key = w.word.trim().toLowerCase();
      if (!used.add(key)) continue;
      selected.add(w);
      taken++;
    }
  }

  for (int i = 0; i < topicIds.length; i++) {
    takeFrom(topicIds[i], base + (i < rem ? 1 : 0));
  }

  // Fill remainder (duplicates skipped) round-robin so short topics don't
  // leave the budget unused.
  if (selected.length < maxStars) {
    bool progressed = true;
    while (selected.length < maxStars && progressed) {
      progressed = false;
      for (final String tid in topicIds) {
        if (selected.length >= maxStars) break;
        final int before = selected.length;
        takeFrom(tid, 1);
        if (selected.length > before) progressed = true;
      }
    }
  }

  return selected;
}

/// Build spiral galaxy layout from a syllabus book (Word Atlas fields preferred).
VocabGalaxyLayout layoutVocabGalaxy(
  SyllabusBook book, {
  Set<String> preferredLemmas = const <String>{},
  int maxStars = kVocabGalaxyMaxStars,
}) {
  final List<SyllabusWord> source = book.words;
  final List<SyllabusWord> words = selectVocabGalaxyWords(
    source,
    maxStars: maxStars,
    preferredLemmas: preferredLemmas,
  );
  final SyllabusBook layoutBook =
      identical(words, source) ? book : book.copyWith(words: words);
  final List<String> topics = _topicsForBook(layoutBook);
  final Map<String, int> topicIndex = <String, int>{
    for (int i = 0; i < topics.length; i++) topics[i]: i,
  };
  final int arms = math.max(topics.length, 1);
  final List<int> counts = List<int>.filled(arms, 0);
  for (final SyllabusWord w in words) {
    final String tid = w.topic.trim().isNotEmpty
        ? w.topic.trim().toLowerCase()
        : guessSceneId('${w.word} ${w.gloss}');
    final int ti = topicIndex[tid] ?? 0;
    counts[ti]++;
  }
  final double avg = words.isEmpty ? 1.0 : words.length / arms;
  final List<VocabGalaxyStar> stars = <VocabGalaxyStar>[];

  for (final SyllabusWord w in words) {
    final String tid = w.topic.trim().isNotEmpty
        ? w.topic.trim().toLowerCase()
        : guessSceneId('${w.word} ${w.gloss}');
    final int ti = topicIndex[tid] ?? 0;
    final _Rand r = _rand(_hashSeed(w.word));
    double gauss() => (r() + r() + r() - 1.5) / 1.5;
    final int cefr = _cefrLevel(w.cefr);
    final double radius = 0.1 + (cefr / 5) * 0.72 + r() * 0.16;
    final double arm = (ti / arms) * math.pi * 2;
    final double spread = math.sqrt(math.max(0.6, counts[ti] / avg));
    final double angle =
        arm + radius * 3.4 + gauss() * (0.05 + 0.03 / radius) * spread;
    final double thick = 0.05 * (1 - radius * 0.6) * spread;
    final double x = math.cos(angle) * radius;
    final double y = gauss() * thick;
    final double z = math.sin(angle) * radius;
    final Color color =
        kVocabGalaxyTopicColors[ti % kVocabGalaxyTopicColors.length];
    stars.add(
      VocabGalaxyStar(
        word: w.word,
        topicId: tid,
        topicIndex: ti,
        cefrLevel: cefr,
        x: x,
        y: y,
        z: z,
        seed: r(),
        color: color,
      ),
    );
  }

  const double mid = 0.62;
  final List<Offset> centers = <Offset>[
    for (int t = 0; t < arms; t++)
      Offset(
        math.cos((t / arms) * math.pi * 2 + mid * 3.4) * mid,
        math.sin((t / arms) * math.pi * 2 + mid * 3.4) * mid,
      ),
  ];

  return VocabGalaxyLayout(
    stars: stars,
    topics: topics,
    topicCenters: centers,
  );
}

String vocabGalaxyTopicLabel(String topicId) =>
    kVocabGalaxyTopicLabelsZh[topicId] ??
    VocabSceneTitle.fromId(topicId);

/// Project 3D galaxy XZ (with slight Y) into 2D painter space.
Offset projectGalaxyPoint({
  required double x,
  required double y,
  required double z,
  required Size size,
  required double scale,
  required Offset pan,
  double yaw = 0.55,
  double pitch = 0.95,
}) {
  final double cy = math.cos(yaw);
  final double sy = math.sin(yaw);
  final double cp = math.cos(pitch);
  final double sp = math.sin(pitch);
  // Rotate around Y then X (simple camera).
  final double x1 = x * cy + z * sy;
  final double z1 = -x * sy + z * cy;
  final double y1 = y * cp - z1 * sp;
  final double z2 = y * sp + z1 * cp;
  final double depth = 1.6 + z2;
  final double px = size.width * 0.5 + (x1 / depth) * size.shortestSide * scale;
  final double py =
      size.height * 0.52 + (y1 / depth) * size.shortestSide * scale;
  return Offset(px, py) + pan;
}

Float32List packStarStates(List<VocabStarState> states) {
  return Float32List.fromList(
    List<double>.generate(states.length, (int i) => states[i].toDouble()),
  );
}
