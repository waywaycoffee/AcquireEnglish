import 'package:common_learn_english/features/reading/data/reading_continuous_tts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Oz public pack path matches the published longanfengyue pages', () {
    expect(
      readingSharedPackRelativePath(
        docId: 'se:l-frank-baum/the-wonderful-wizard-of-oz',
        voice: 'longanfengyue',
        pageIndex: 0,
      ),
      'media/reading/packs/se-l-frank-baum-the-wonderful-wizard-of-oz/longanfengyue/page-0.json',
    );
  });

  test('pack segment lowercases and strips unsafe characters', () {
    expect(
      readingSharedPackSegment('  SE:L-Frank_Baum/Oz  '),
      'se-l-frank_baum-oz',
    );
    expect(readingSharedPackSegment('---', fallback: 'doc'), 'doc');
  });
}
