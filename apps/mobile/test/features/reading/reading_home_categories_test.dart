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

    // Shelf is the default landing.
    expect(find.text('阅读'), findsOneWidget);
    expect(find.byKey(const Key('reading-tab-shelf')), findsOneWidget);
    expect(find.text('我的书架'), findsOneWidget);
    expect(find.text('A Morning Walk'), findsOneWidget);
    expect(find.text('名著精选'), findsNothing);

    await tester.tap(find.byKey(const Key('reading-tab-discover')));
    await tester.pump();

    // PRD discover taxonomy, in order.
    for (final String title in const <String>[
      '今日片',
      '名著精读',
      '故事 / 童话',
      '新闻 / 时文',
      '考试阅读',
      '有声读物',
      'K12 教材精选',
    ]) {
      await tester.scrollUntilVisible(
        find.text(title),
        400,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text(title), findsOneWidget);
    }
    expect(find.text('我的书架'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}