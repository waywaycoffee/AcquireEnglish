import 'package:common_learn_english/features/words/domain/syllabus_book.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('SyllabusWord keeps atlas media fields round-trip', () {
    final SyllabusWord word = SyllabusWord.fromJson(<String, Object?>{
      'word': 'Library',
      'gloss': '图书馆',
      'ipa': '/ˈlaɪbrəri/',
      'cefr': 'A1',
      'topic': 'education',
      'example': 'I go to the library.',
      'exampleZh': '我去图书馆。',
      'image': 'https://example.com/library.webp',
      'audioUk': 'https://example.com/uk.mp3',
      'audioUs': 'https://example.com/us.mp3',
      'audioEx': 'https://example.com/ex.mp3',
    });
    expect(word.word, 'library');
    expect(word.hasIllustration, isTrue);
    expect(word.preferredAudioUrl, 'https://example.com/uk.mp3');
    final Map<String, Object?> json = word.toJson();
    expect(json['image'], contains('library.webp'));
    expect(json.containsKey('audioUk'), isTrue);
    final SyllabusWord again = SyllabusWord.fromJson(json);
    expect(again.exampleZh, '我去图书馆。');
  });

  test('legacy word+gloss JSON still parses', () {
    final SyllabusWord word = SyllabusWord.fromJson(<String, Object?>{
      'word': 'apple',
      'gloss': '苹果',
    });
    expect(word.imageUrl, isEmpty);
    expect(word.toJson().keys, <String>['word', 'gloss']);
  });
}
