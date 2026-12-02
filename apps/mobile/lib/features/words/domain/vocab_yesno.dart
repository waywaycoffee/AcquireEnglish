import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart';

/// Yes/No + pseudoword receptive vocabulary test (X-Lex / V_YesNo).
const int kVocabYesNoPoolSize = 20000;
const String kVocabYesNoRealAsset =
    'assets/data/vocab_test/real_words_seed.json';
const String kVocabYesNoPseudoAsset =
    'assets/data/vocab_test/pseudowords.json';

const List<({String key, int lo, int hi, int pool})> kVocabYesNoLayers =
    <({String key, int lo, int hi, int pool})>[
      (key: '0-1000', lo: 1, hi: 1000, pool: 1000),
      (key: '1001-3000', lo: 1001, hi: 3000, pool: 2000),
      (key: '3001-6000', lo: 3001, hi: 6000, pool: 3000),
      (key: '6001-10000', lo: 6001, hi: 10000, pool: 4000),
      (key: '10001-20000', lo: 10001, hi: 20000, pool: 10000),
    ];

class VocabYesNoItem {
  const VocabYesNoItem({
    required this.word,
    required this.isReal,
    this.rank,
    this.layer,
  });

  factory VocabYesNoItem.fromJson(Map<String, dynamic> json) {
    final String word = (json['word'] as String? ?? '').trim().toLowerCase();
    final bool isReal = json['is_real'] == true;
    final int? rank = (json['rank'] as num?)?.toInt();
    final String? layer = (json['layer'] as String?)?.trim();
    return VocabYesNoItem(
      word: word,
      isReal: isReal,
      rank: rank,
      layer: layer?.isEmpty == true ? null : layer,
    );
  }

  final String word;
  final bool isReal;
  final int? rank;
  final String? layer;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'word': word,
        'is_real': isReal,
        if (rank != null) 'rank': rank,
        if (layer != null) 'layer': layer,
      };
}

class VocabYesNoSession {
  const VocabYesNoSession({
    required this.testId,
    required this.testType,
    required this.items,
    required this.nReal,
    required this.nPseudo,
  });

  final String testId;
  final String testType;
  final List<VocabYesNoItem> items;
  final int nReal;
  final int nPseudo;
}

class VocabYesNoResult {
  const VocabYesNoResult({
    required this.estimate,
    required this.ciLow,
    required this.ciHigh,
    required this.pf,
    required this.ph,
    required this.pTrue,
    required this.layerStats,
    required this.unknownWords,
    required this.knownWords,
    required this.cefr,
    required this.examLabel,
    required this.reliability,
    required this.hitCount,
    required this.falseAlarmCount,
    required this.nReal,
    required this.nPseudo,
    this.poolSize = kVocabYesNoPoolSize,
  });

  factory VocabYesNoResult.fromJson(Map<String, dynamic> json) {
    final Map<String, dynamic> layers =
        (json['layer_stats'] as Map?)?.cast<String, dynamic>() ??
            const <String, dynamic>{};
    return VocabYesNoResult(
      estimate: (json['estimate'] as num?)?.round() ?? 0,
      ciLow: (json['ci_low'] as num?)?.round() ?? 0,
      ciHigh: (json['ci_high'] as num?)?.round() ?? 0,
      pf: (json['pf'] as num?)?.toDouble() ?? 0,
      ph: (json['ph'] as num?)?.toDouble() ?? 0,
      pTrue: (json['p_true'] as num?)?.toDouble() ?? 0,
      layerStats: <String, double>{
        for (final MapEntry<String, dynamic> e in layers.entries)
          e.key: (e.value as num?)?.toDouble() ?? 0,
      },
      unknownWords: (json['unknown_words'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(growable: false),
      knownWords: (json['known_words'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(growable: false),
      cefr: (json['cefr'] as String?)?.trim() ?? '',
      examLabel: (json['exam_label'] as String?)?.trim() ?? '',
      reliability: (json['reliability'] as String?)?.trim() ?? 'medium',
      hitCount: (json['hit_count'] as num?)?.toInt() ?? 0,
      falseAlarmCount: (json['false_alarm_count'] as num?)?.toInt() ?? 0,
      nReal: (json['n_real'] as num?)?.toInt() ?? 0,
      nPseudo: (json['n_pseudo'] as num?)?.toInt() ?? 0,
      poolSize: (json['pool_size'] as num?)?.toInt() ?? kVocabYesNoPoolSize,
    );
  }

  final int estimate;
  final int ciLow;
  final int ciHigh;
  final double pf;
  final double ph;
  final double pTrue;
  final Map<String, double> layerStats;
  final List<String> unknownWords;
  final List<String> knownWords;
  final String cefr;
  final String examLabel;
  final String reliability;
  final int hitCount;
  final int falseAlarmCount;
  final int nReal;
  final int nPseudo;
  final int poolSize;

  String get reliabilityHint {
    if (pf > 0.2) return '本次猜测较多，结果仅供参考';
    if (pf >= 0.1) return '存在少量猜测';
    return '结果可信度较高';
  }

  Map<String, dynamic> toHistoryEntry({String? testType}) => <String, dynamic>{
        'estimate': estimate,
        'ciLow': ciLow,
        'ciHigh': ciHigh,
        'pf': pf,
        'ph': ph,
        'pTrue': pTrue,
        'reliability': reliability,
        'nReal': nReal,
        'nPseudo': nPseudo,
        'testType': testType ?? '',
        'at': DateTime.now().toUtc().toIso8601String(),
        'layerStats': layerStats,
      };
}

/// One past Yes/No run used for multi-test fusion.
class VocabYesNoHistoryEntry {
  const VocabYesNoHistoryEntry({
    required this.estimate,
    required this.ciLow,
    required this.ciHigh,
    required this.pf,
    required this.reliability,
    this.nReal = 20,
    this.testType = '',
    this.at = '',
  });

  factory VocabYesNoHistoryEntry.fromJson(Map<String, dynamic> json) {
    return VocabYesNoHistoryEntry(
      estimate: (json['estimate'] as num?)?.round() ?? 0,
      ciLow: (json['ciLow'] as num?)?.round() ??
          (json['ci_low'] as num?)?.round() ??
          0,
      ciHigh: (json['ciHigh'] as num?)?.round() ??
          (json['ci_high'] as num?)?.round() ??
          0,
      pf: (json['pf'] as num?)?.toDouble() ?? 0,
      reliability: (json['reliability'] as String?)?.trim() ?? 'medium',
      nReal: (json['nReal'] as num?)?.toInt() ??
          (json['n_real'] as num?)?.toInt() ??
          20,
      testType: (json['testType'] as String?)?.trim() ?? '',
      at: (json['at'] as String?)?.trim() ?? '',
    );
  }

  final int estimate;
  final int ciLow;
  final int ciHigh;
  final double pf;
  final String reliability;
  final int nReal;
  final String testType;
  final String at;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'estimate': estimate,
        'ciLow': ciLow,
        'ciHigh': ciHigh,
        'pf': pf,
        'reliability': reliability,
        'nReal': nReal,
        'testType': testType,
        'at': at,
      };
}

class VocabYesNoFusedEstimate {
  const VocabYesNoFusedEstimate({
    required this.estimate,
    required this.ciLow,
    required this.ciHigh,
    required this.sampleCount,
    required this.cefr,
    required this.examLabel,
  });

  final int estimate;
  final int ciLow;
  final int ciHigh;
  final int sampleCount;
  final String cefr;
  final String examLabel;
}

double _historyWeight(VocabYesNoHistoryEntry entry) {
  // Inverse-variance from CI width; floor SE so one lucky run cannot dominate.
  final double halfWidth =
      math.max(200.0, (entry.ciHigh - entry.ciLow).abs() / 2.0);
  final double se = math.max(400.0, halfWidth / 1.96);
  double w = 1.0 / (se * se);
  // More real items → slightly more weight (standard > quick).
  w *= math.min(1.4, 0.7 + entry.nReal / 50.0);
  // Down-weight guessing sessions hard.
  if (entry.pf > 0.25) {
    w *= 0.08;
  } else if (entry.pf > 0.2) {
    w *= 0.25;
  } else if (entry.pf >= 0.1) {
    w *= 0.7;
  }
  if (entry.reliability == 'low') {
    w *= 0.35;
  } else if (entry.reliability == 'medium') {
    w *= 0.75;
  }
  return w;
}

int _snapVocab(double value) {
  final double clamped = value.clamp(0.0, kVocabYesNoPoolSize.toDouble());
  return ((clamped / 10).round() * 10).clamp(0, kVocabYesNoPoolSize);
}

/// Fuse recent Yes/No runs (inverse-variance + mild conservative prior).
///
/// A single high outlier (e.g. 16k) is pulled down until more honest
/// retests accumulate evidence.
VocabYesNoFusedEstimate fuseVocabYesNoHistory(
  Iterable<VocabYesNoHistoryEntry> history, {
  int maxSamples = 8,
  double priorEstimate = 3200,
  // ≈ one virtual observation with SE≈1000; tames a single lucky 16k.
  double priorWeight = 0.000001,
}) {
  final List<VocabYesNoHistoryEntry> recent = history
      .where((VocabYesNoHistoryEntry e) => e.estimate >= 0)
      .toList(growable: false)
      .reversed
      .take(maxSamples)
      .toList(growable: false)
      .reversed
      .toList(growable: false);

  if (recent.isEmpty) {
    final String cefr = cefrForEstimate(priorEstimate);
    return VocabYesNoFusedEstimate(
      estimate: _snapVocab(priorEstimate),
      ciLow: _snapVocab(priorEstimate * 0.55),
      ciHigh: _snapVocab(priorEstimate * 1.55),
      sampleCount: 0,
      cefr: cefr,
      examLabel: examLabelForCefr(cefr),
    );
  }

  var num = priorWeight * priorEstimate;
  var den = priorWeight;
  for (final VocabYesNoHistoryEntry entry in recent) {
    final double w = _historyWeight(entry);
    num += w * entry.estimate;
    den += w;
  }
  final double fused = den <= 0 ? priorEstimate : num / den;
  // Approximate fused SE from total precision.
  final double fusedSe = den <= 0 ? 1800.0 : 1.0 / math.sqrt(den);
  final String cefr = cefrForEstimate(fused);
  return VocabYesNoFusedEstimate(
    estimate: _snapVocab(fused),
    ciLow: _snapVocab(math.max(0, fused - 1.96 * fusedSe)),
    ciHigh: _snapVocab(math.min(kVocabYesNoPoolSize.toDouble(), fused + 1.96 * fusedSe)),
    sampleCount: recent.length,
    cefr: cefr,
    examLabel: examLabelForCefr(cefr),
  );
}

String layerForRank(int rank) {
  for (final layer in kVocabYesNoLayers) {
    if (rank >= layer.lo && rank <= layer.hi) return layer.key;
  }
  return '10001-20000';
}

String cefrForEstimate(num estimate) {
  if (estimate < 1000) return 'A1';
  if (estimate < 2000) return 'A2';
  if (estimate < 4000) return 'B1';
  if (estimate < 6000) return 'B2';
  if (estimate < 8000) return 'C1';
  return 'C2';
}

String examLabelForCefr(String cefr) {
  return switch (cefr) {
    'A1' => '小学 / 入门',
    'A2' => '中考基础 / KET',
    'B1' => '中考进阶 / PET',
    'B2' => '高考 / 四级',
    'C1' => '六级 / 雅思准备',
    'C2' => '雅思托福冲刺',
    _ => '综合英语',
  };
}

({int nReal, int nPseudo}) vocabYesNoCounts(String testType) {
  return testType == 'quick'
      ? (nReal: 20, nPseudo: 10)
      : (nReal: 50, nPseudo: 25);
}

VocabYesNoResult scoreVocabYesNo({
  required List<VocabYesNoItem> items,
  required Map<String, String> answers,
}) {
  final List<VocabYesNoItem> reals =
      items.where((VocabYesNoItem i) => i.isReal).toList(growable: false);
  final List<VocabYesNoItem> pseudos =
      items.where((VocabYesNoItem i) => !i.isReal).toList(growable: false);
  if (reals.isEmpty || pseudos.isEmpty) {
    throw StateError('test items incomplete');
  }

  String ans(String word) =>
      (answers[word] ?? answers[word.toLowerCase()] ?? '').trim().toLowerCase();

  var hit = 0;
  var falseAlarm = 0;
  final List<String> unknown = <String>[];
  final List<String> known = <String>[];
  final Map<String, List<int>> layerHits = <String, List<int>>{
    for (final layer in kVocabYesNoLayers) layer.key: <int>[],
  };

  for (final VocabYesNoItem item in reals) {
    final bool yes = ans(item.word) == 'yes';
    final String layer =
        item.layer ?? layerForRank(item.rank ?? kVocabYesNoPoolSize);
    if (yes) {
      hit += 1;
      known.add(item.word);
    } else {
      unknown.add(item.word);
    }
    layerHits.putIfAbsent(layer, () => <int>[]).add(yes ? 1 : 0);
  }
  for (final VocabYesNoItem item in pseudos) {
    if (ans(item.word) == 'yes') falseAlarm += 1;
  }

  final int nReal = reals.length;
  final int nPseudo = pseudos.length;
  final double ph = hit / nReal;
  final double pf = falseAlarm / nPseudo;
  final double pTrueGlobal = math.max(ph - pf, 0.0);

  final Map<String, double> layerStats = <String, double>{};
  var estimate = 0.0;
  var varSum = 0.0;
  for (final layer in kVocabYesNoLayers) {
    final List<int> obs = layerHits[layer.key] ?? const <int>[];
    if (obs.isEmpty) {
      layerStats[layer.key] = 0;
      continue;
    }
    final double phL = obs.reduce((a, b) => a + b) / obs.length;
    final double pL = math.max(phL - pf, 0.0);
    layerStats[layer.key] = double.parse(pL.toStringAsFixed(4));
    estimate += pL * layer.pool;
    final double varPh = phL * (1 - phL) / math.max(1, obs.length);
    final double varPf = pf * (1 - pf) / math.max(1, nPseudo);
    varSum += layer.pool * layer.pool * (varPh + varPf);
  }

  if (pTrueGlobal <= 0) {
    estimate = 0;
    for (final String key in layerStats.keys) {
      layerStats[key] = 0;
    }
  }

  final double se = math.sqrt(math.max(0.0, varSum));
  final double ciLow = math.max(0.0, estimate - 1.96 * se);
  final double ciHigh =
      math.min(kVocabYesNoPoolSize.toDouble(), estimate + 1.96 * se);
  estimate = estimate.clamp(0.0, kVocabYesNoPoolSize.toDouble());
  final String cefr = cefrForEstimate(estimate);

  int snap(double v) => ((v / 10).round() * 10)
      .clamp(0, kVocabYesNoPoolSize)
      .toInt();

  return VocabYesNoResult(
    estimate: snap(estimate),
    ciLow: snap(ciLow),
    ciHigh: snap(ciHigh),
    pf: double.parse(pf.toStringAsFixed(4)),
    ph: double.parse(ph.toStringAsFixed(4)),
    pTrue: double.parse(math.max(pTrueGlobal, 0.0).toStringAsFixed(4)),
    layerStats: layerStats,
    unknownWords: unknown,
    knownWords: known,
    cefr: cefr,
    examLabel: examLabelForCefr(cefr),
    reliability: pf > 0.2 ? 'low' : (pf >= 0.1 ? 'medium' : 'high'),
    hitCount: hit,
    falseAlarmCount: falseAlarm,
    nReal: nReal,
    nPseudo: nPseudo,
  );
}

Future<VocabYesNoSession> buildLocalVocabYesNoSession({
  required String testType,
  math.Random? random,
}) async {
  final ({int nReal, int nPseudo}) counts = vocabYesNoCounts(testType);
  final math.Random rng = random ?? math.Random();
  final String realRaw = await rootBundle.loadString(kVocabYesNoRealAsset);
  final String pseudoRaw = await rootBundle.loadString(kVocabYesNoPseudoAsset);
  final List<dynamic> realJson = jsonDecode(realRaw) as List<dynamic>;
  final List<dynamic> pseudoJson = jsonDecode(pseudoRaw) as List<dynamic>;

  final Map<String, List<VocabYesNoItem>> byLayer = <String, List<VocabYesNoItem>>{
    for (final layer in kVocabYesNoLayers) layer.key: <VocabYesNoItem>[],
  };
  for (final dynamic row in realJson) {
    if (row is! Map) continue;
    final Map<String, dynamic> map = Map<String, dynamic>.from(row);
    final String word = (map['word'] as String? ?? '').trim().toLowerCase();
    final int rank = (map['rank'] as num?)?.toInt() ?? 0;
    if (word.isEmpty || rank <= 0) continue;
    final String layer = (map['layer'] as String?)?.trim().isNotEmpty == true
        ? (map['layer'] as String).trim()
        : layerForRank(rank);
    byLayer.putIfAbsent(layer, () => <VocabYesNoItem>[]).add(
          VocabYesNoItem(word: word, isReal: true, rank: rank, layer: layer),
        );
  }

  final List<int> weights =
      kVocabYesNoLayers.map((e) => e.pool).toList(growable: false);
  final int weightSum = weights.fold(0, (a, b) => a + b);
  final List<int> alloc = weights
      .map((w) => math.max(1, (counts.nReal * w / weightSum).round()))
      .toList(growable: true);
  while (alloc.reduce((a, b) => a + b) > counts.nReal) {
    final int i = alloc.indexOf(alloc.reduce(math.max));
    if (alloc[i] > 1) {
      alloc[i] -= 1;
    } else {
      break;
    }
  }
  while (alloc.reduce((a, b) => a + b) < counts.nReal) {
    var best = 0;
    var bestScore = -1.0;
    for (var i = 0; i < weights.length; i++) {
      final double score = weights[i] / math.max(1, alloc[i]);
      if (score > bestScore) {
        bestScore = score;
        best = i;
      }
    }
    alloc[best] += 1;
  }

  final List<VocabYesNoItem> picked = <VocabYesNoItem>[];
  final Set<String> used = <String>{};
  for (var i = 0; i < kVocabYesNoLayers.length; i++) {
    final String key = kVocabYesNoLayers[i].key;
    final List<VocabYesNoItem> pool = List<VocabYesNoItem>.from(byLayer[key] ?? []);
    pool.shuffle(rng);
    var got = 0;
    for (final VocabYesNoItem item in pool) {
      if (used.contains(item.word)) continue;
      used.add(item.word);
      picked.add(item);
      got += 1;
      if (got >= alloc[i]) break;
    }
  }

  final List<String> pseudos = pseudoJson
      .map((e) => e.toString().trim().toLowerCase())
      .where((w) => w.isNotEmpty && !used.contains(w))
      .toList(growable: false)
    ..shuffle(rng);
  if (pseudos.length < counts.nPseudo || picked.length < counts.nReal) {
    throw StateError('本地词库不足以出题');
  }
  final List<VocabYesNoItem> items = <VocabYesNoItem>[
    ...picked.take(counts.nReal),
    ...pseudos.take(counts.nPseudo).map(
          (w) => VocabYesNoItem(word: w, isReal: false),
        ),
  ]..shuffle(rng);

  return VocabYesNoSession(
    testId: 'local-${DateTime.now().microsecondsSinceEpoch}',
    testType: testType == 'quick' ? 'quick' : 'standard',
    items: items,
    nReal: counts.nReal,
    nPseudo: counts.nPseudo,
  );
}
