import 'package:common_learn_english/features/reading/data/reading_catalog.dart';
import 'package:common_learn_english/features/reading/domain/reading_doc.dart';
import 'package:common_learn_english/features/reading/presentation/reading_catalog_provider.dart';
import 'package:common_learn_english/features/reading/presentation/reading_home_categories_view.dart';
import 'package:common_learn_english/features/sync/data/acquire_api_client.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

class _MagazineTapbookApi extends AcquireApiClient {
  _MagazineTapbookApi() : super(Dio());

  @override
  Future<List<Map<String, dynamic>>> listReadingTapbooks() async =>
      <Map<String, dynamic>>[
        <String, dynamic>{
          'book_id': 'tap-mg-001',
          'title': 'mg_001',
          'category': '扫描杂志',
          'series': 'magazine',
          'cover_url': '',
        },
      ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues(<String, Object>{});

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
          acquireApiClientProvider.overrideWithValue(_MagazineTapbookApi()),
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
      '杂志阅读',
      '分级新闻',
      'News in Levels',
      'Lit2Go 听读',
      '新概念英语全四册',
    ]) {
      // Keep each step below the viewport so short, lazy sections are
      // still visited when the catalog is empty.
      final Finder list = find.byType(Scrollable).first;
      for (
        int step = 0;
        step < 60 && find.text(title).evaluate().isEmpty;
        step++
      ) {
        await tester.drag(list, const Offset(0, -180));
        await tester.pumpAndSettle();
      }
      expect(find.text(title), findsOneWidget, reason: title);
      await tester.ensureVisible(find.text(title));
      await tester.pumpAndSettle();
      expect(find.text(title).hitTestable(), findsOneWidget, reason: title);
    }
    expect(tester.takeException(), isNull);
  });
}
