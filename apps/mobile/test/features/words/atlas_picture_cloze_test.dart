import 'package:common_learn_english/features/words/presentation/widgets/atlas/atlas_picture_cloze.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('clozeSentence blanks the headword case-insensitively', () {
    expect(
      AtlasPictureCloze.clozeSentence(
        'I borrowed three books from the library after school.',
        'library',
      ),
      'I borrowed three books from the ______ after school.',
    );
    expect(
      AtlasPictureCloze.clozeSentence('Library cards help readers.', 'library'),
      '______ cards help readers.',
    );
  });
}
