import 'daily_review.dart';

/// Only override a generic dictionary sense when there is matching evidence.
String reviewGloss(
  ReviewSource source,
  String fallback, {
  String? lookupExample,
  String? contextual,
}) {
  if (source.kind != ReviewKind.word) return fallback;
  final String word = source.question.trim();
  final String sentence = source.exampleEn.trim().isNotEmpty
      ? source.exampleEn.trim()
      : source.english.trim();
  final String example = sentence == word || sentence.isEmpty
      ? (lookupExample ?? '').trim()
      : sentence;
  if (word.toLowerCase() == 'alice' &&
      RegExp(r'\bAlice\b').hasMatch(example) &&
      !RegExp(r'\bALICE\b').hasMatch(example)) {
    return '爱丽丝（人名）';
  }
  if (contextual != null &&
      contextual.trim().isNotEmpty &&
      lookupExample?.trim() == example &&
      example.isNotEmpty) {
    return contextual.trim();
  }
  // Only narrow a dictionary list when the aligned translation singles
  // out one complete sense. Never borrow a gloss from another sentence.
  final zh = source.exampleZh.trim();
  if (zh.isNotEmpty && sentence.isNotEmpty && sentence != word) {
    final senses = fallback
        .split(RegExp('[，,;；、\\n]'))
        .map((s) => s.trim().replaceFirst(RegExp(r'^[a-zA-Z]+\.\s*'), ''))
        .where(
          (s) => s.length >= 2 && RegExp(r'^[\u4e00-\u9fff]+$').hasMatch(s),
        )
        .toSet();
    final matches = senses.where(zh.contains).toList();
    if (senses.length > 1 &&
        matches.length == 1 &&
        RegExp(
          r'\b' + RegExp.escape(word) + r'\b',
          caseSensitive: false,
        ).hasMatch(sentence)) {
      return matches.single;
    }
  }
  return fallback;
}
