import 'dart:math' as math;

import 'reading_lexile_words.dart';

/// 蓝思（Lexile）换算与近似估算。
///
/// 官方 Lexile 由 MetaMetrics 的私有公式 + 十亿级词语料库产出，没有公开的
/// 开源实现；这里用社区公开的近似回归（以 Dale-Chall 常见词表作词频代理）：
///   Lexile ≈ 474.5·ln(词数/句数) + 634.3·(难词占比) + 149.3·(平均词长) − 1159.3
/// 结果按 5L 取整。仅作量级参考，文案统一写“蓝思约”。
String readingLexileFromLevel(String level) {
  switch (level.trim().toUpperCase()) {
    case 'A0':
    case 'PRE-A1':
      return '蓝思约 BR-200L';
    case 'A1':
      return '蓝思约 200L-400L';
    case 'A2':
      return '蓝思约 400L-600L';
    case 'B1':
      return '蓝思约 600L-800L';
    case 'B2':
      return '蓝思约 800L-1000L';
    case 'C1':
      return '蓝思约 1000L-1200L';
    case 'C2':
      return '蓝思约 1200L-1400L';
    default:
      return '';
  }
}

/// 按公开近似公式算出的单一蓝思值（5L 取整）；样本不足返回 null。
int? readingLexileScore(String text) {
  final String sample = text.length > 20000 ? text.substring(0, 20000) : text;
  final List<String> tokens = RegExp("[A-Za-z][A-Za-z']*")
      .allMatches(sample)
      .map((RegExpMatch m) => m.group(0)!.toLowerCase())
      .toList(growable: false);
  if (tokens.length < 40) return null;
  final int sentenceCount = sample
      .split(RegExp('[.!?]+'))
      .where((String s) => s.trim().isNotEmpty)
      .length;
  final int wordCount = tokens.length;
  final int letters = tokens.fold<int>(0, (int a, String w) => a + w.length);
  final int difficult =
      tokens.where((String w) => !kLexileFamiliarWords.contains(w)).length;
  final double score = 474.5 * math.log(wordCount / math.max(1, sentenceCount)) +
      634.3 * (difficult / wordCount) +
      149.3 * (letters / wordCount) -
      1159.3;
  final int rounded = (score / 5).round() * 5;
  return rounded.clamp(-200, 1800);
}

/// 无等级书目：给出单一近似蓝思值。
String readingLexileEstimateForText(String text) {
  final int? score = readingLexileScore(text);
  if (score == null) return '';
  return score < 0 ? '蓝思约 BR（初级）' : '蓝思约 ${score}L';
}
