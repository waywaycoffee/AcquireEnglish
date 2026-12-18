import 'dart:convert';

import 'package:crypto/crypto.dart';

typedef CambridgeWord = ({String word, String meaning});

class CambridgeWordPack {
  CambridgeWordPack(this.words, this.digest);
  final List<CambridgeWord> words;
  final String digest;

  factory CambridgeWordPack.parse(
    String level,
    String digest,
    List<int> bytes,
  ) {
    if (bytes.length > 1000000 || sha256.convert(bytes).toString() != digest) {
      throw const FormatException('词包校验失败');
    }
    final data = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    final rows = data['words'] as List<dynamic>;
    if (data['schema'] != 1 ||
        data['level'] != level ||
        rows.isEmpty ||
        rows.length > 5000) {
      throw const FormatException('词包版本或级别不匹配');
    }
    final words = <CambridgeWord>[];
    final seen = <String>{};
    for (final row in rows) {
      if (row case [String word, String meaning]) {
        if (word.trim().isNotEmpty &&
            meaning.trim().isNotEmpty &&
            seen.add(word.toLowerCase())) {
          words.add((word: word, meaning: meaning));
          continue;
        }
      }
      throw const FormatException('词条无效');
    }
    return CambridgeWordPack(words, digest);
  }
}

List<CambridgeWord> practiceQueue(
  List<CambridgeWord> words,
  Map<String, int> due,
  int now,
) {
  final reviews =
      words
          .where((w) => due.containsKey(w.word) && due[w.word]! <= now)
          .toList()
        ..sort((a, b) => due[a.word]!.compareTo(due[b.word]!));
  return [
    ...reviews.take(5),
    ...words.where((w) => !due.containsKey(w.word)),
    ...reviews.skip(5),
  ].take(10).toList();
}

bool spellingMatches(String answer, String word) =>
    answer.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ') ==
    word.toLowerCase();
