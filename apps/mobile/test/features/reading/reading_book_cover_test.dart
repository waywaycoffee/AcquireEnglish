import 'package:common_learn_english/features/reading/data/reading_cover_cache.dart';
import 'package:common_learn_english/features/reading/presentation/reading_book_cover.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('picture books with a shared long path keep distinct jackets', () {
    const prefix = 'https://example.org/media/reading/tapbooks/raz/level-aa/illustrated/';
    expect(
      readingCoverCacheKey('${prefix}lake.jpg'),
      isNot(readingCoverCacheKey('${prefix}fish.jpg')),
    );
    expect(readingCoverCacheKey('/media/reading/covers/abcdef12.jpg'), 'abcdef12');
  });

  testWidgets('standing hardcover shows spine title and imprint', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 110,
              height: 150,
              child: ReadingBookCover(
                title: 'The Lost Key',
                subtitle: 'A1 mystery',
              ),
            ),
          ),
        ),
      ),
    );

    // Front board + vertical spine title.
    expect(find.text('The Lost Key'), findsNWidgets(2));
    expect(find.text('A1 mystery'), findsOneWidget);
    expect(find.text('ACQUIRE ENGLISH'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('flat poster cover keeps level label', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 110,
              height: 150,
              child: ReadingBookCover(
                title: 'Grade 4 Textbook',
                level: 'G4',
                standing: false,
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text('Grade 4 Textbook'), findsOneWidget);
    expect(find.text('G4'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
