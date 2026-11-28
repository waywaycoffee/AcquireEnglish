import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:common_learn_english/features/reading/domain/reading_doc.dart';
import 'package:common_learn_english/features/reading/presentation/reading_home_categories_view.dart';

void main() {
  testWidgets('reading home shows category headers and cloth covers', (
    WidgetTester tester,
  ) async {
    final List<ReadingDoc> books = <ReadingDoc>[
      ReadingDoc(
        id: 'a',
        title: 'A Morning Walk',
        sourceType: ReadingSourceType.builtin,
        plainText: 'hello world ' * 40,
        createdAt: DateTime(2024),
        level: 'A1',
      ),
    ];

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: ReadingHomeCategoriesView(
              books: books,
              progress: const <String, ReadingProgress>{},
              onOpenBook: (_) {},
              onLongPressBook: (_) {},
              onOpenCatalog: (_, __) {},
              onImport: () {},
              onSearch: () {},
              onMoreActions: () {},
            ),
          ),
        ),
      ),
    );

    expect(find.text('阅读'), findsOneWidget);
    expect(find.text('我的书'), findsOneWidget);
    expect(find.text('A Morning Walk'), findsOneWidget);
    expect(find.text('名著精选'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}