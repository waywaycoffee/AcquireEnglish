import 'package:common_learn_english/features/reading/data/reading_catalog.dart';
import 'package:common_learn_english/features/reading/domain/reading_doc.dart';
import 'package:common_learn_english/features/reading/presentation/reading_catalog_provider.dart';
import 'package:common_learn_english/features/reading/presentation/reading_home_categories_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _EmptyCatalogClient extends ReadingCatalogClient {
  _EmptyCatalogClient() : super(apiBaseUrl: 'http://127.0.0.1');

  @override
  Future<List<ReadingCatalogEntry>> listRoot(ReadingCatalogKind kind) async =>
      const <ReadingCatalogEntry>[];

  @override
  Future<List<ReadingCatalogEntry>> listPath({
    required ReadingCatalogKind kind,
    required String path,
  }) async => const <ReadingCatalogEntry>[];

  @override
  Future<List<ReadingCatalogEntry>> listStarterEntries() async =>
      const <ReadingCatalogEntry>[];
}

void main() {
  testWidgets('reading home is 分类横滑封面墙 with 立体书 covers', (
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
        // ignore: always_specify_types — riverpod 3 keeps Override unexported
        overrides: [
          readingCatalogClientProvider.overrideWithValue(_EmptyCatalogClient()),
        ],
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
    await tester.pumpAndSettle();

    expect(find.text('阅读'), findsOneWidget);
    expect(find.text('我的书'), findsOneWidget);
    expect(find.byKey(const Key('reading-tab-shelf')), findsNothing);
    // Standing cover paints title on front + spine, plus the row caption.
    expect(find.text('A Morning Walk'), findsAtLeastNWidgets(2));

    // Discover rails share the same cover-wall scroll (no shelf tab).
    for (final String title in const <String>[
      '今日片',
      '名著精选',
      '儿童绘本',
      '分级新闻',
      'News in Levels',
      'Lit2Go 听读',
      '新概念英语全四册',
    ]) {
      await tester.scrollUntilVisible(
        find.text(title),
        400,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text(title), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });
}
