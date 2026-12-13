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
  return fallback;
}
