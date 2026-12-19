import 'package:common_learn_english/features/line_lesson/line_lesson_catalog.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('catalog highlights a key pattern and grades the rewrite', () async {
    final String raw = await rootBundle.loadString(LineLessonCatalog.assetPath);
    final LineLessonCatalog catalog = LineLessonCatalog.parse(raw);
    final LineMatch hit = catalog.matchSentence(
      'Would you mind opening the window?',
    );
    expect(hit.primary?.pattern.id, 'would-you-mind');
    expect(hit.glosses.map((LineGloss gloss) => gloss.word), contains('window'));
    expect(
      LineLessonCatalog.answersMatch(
        'Would you mind closing the door',
        hit.quiz!.answer,
      ),
      isTrue,
    );
    final LineMatch once = catalog.matchSentence('I want the more useful plan.');
    expect(
      once.patterns.map((LinePatternHit row) => row.pattern.id),
      isNot(contains('the-more')),
    );
    final LineMatch twice = catalog.matchSentence(
      'The more you read, the more you learn.',
    );
    expect(twice.primary?.pattern.id, 'the-more');
    expect(catalog.expressions.length, greaterThanOrEqualTo(8));
  });
}
