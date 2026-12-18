import 'dart:convert';
import 'package:common_learn_english/features/cambridge/domain/cambridge_words.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('pack checks digest and level', () {
    final data = utf8.encode(
      '{"schema":1,"level":"ket","words":[["book","书"]]}',
    );
    final digest = sha256.convert(data).toString();
    expect(
      CambridgeWordPack.parse('ket', digest, data).words.single.word,
      'book',
    );
    expect(
      () => CambridgeWordPack.parse('ket', 'bad', data),
      throwsFormatException,
    );
    expect(
      () => CambridgeWordPack.parse('pet', digest, data),
      throwsFormatException,
    );
  });
  test('review before new words, exclude future reviews, limit to ten', () {
    final words = List.generate(20, (i) => (word: 'w$i', meaning: '词'));
    final queue = practiceQueue(words, {'w0': 11, 'w15': 10, 'w17': 0}, 10);
    expect(queue, hasLength(10));
    expect(queue.take(3), [words[17], words[15], words[1]]);
    expect(queue, isNot(contains(words.first)));
    expect(spellingMatches(' All  Right ', 'all right'), isTrue);
  });
}
