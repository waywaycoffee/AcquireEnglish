import 'package:common_learn_english/features/reading/domain/reading_doc.dart';
import 'package:common_learn_english/features/reading/presentation/reading_bookshelf_home.dart';
import 'package:common_learn_english/features/reading/presentation/reading_library_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

class _Shelf extends ReadingLibraryNotifier {
  @override
  ReadingLibraryState build() => ReadingLibraryState(
    userDocs: <ReadingDoc>[
      for (final String name in <String>['First', 'Latest'])
        ReadingDoc(
          id: name,
          title: name,
          sourceType: ReadingSourceType.builtin,
          plainText: 'A story',
          createdAt: DateTime(2020),
        ),
    ],
    progress: <String, ReadingProgress>{
      for (final String name in <String>['First', 'Latest', 'Removed'])
        name: ReadingProgress(
          docId: name,
          percent: 0.42,
          lastOpenedAt: DateTime(
            name == 'Latest'
                ? 2025
                : name == 'First'
                ? 2024
                : 2026,
          ),
        ),
    },
  );
}

void main() {
  testWidgets(
    'narrow bookshelf resumes latest available title and exposes four categories',
    (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 740));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final GoRouter router = GoRouter(
        routes: <RouteBase>[
          GoRoute(path: '/', builder: (_, __) => const ReadingBookshelfHome()),
          GoRoute(
            path: '/reading/:id',
            builder: (_, GoRouterState state) =>
                Scaffold(body: Text(state.uri.toString())),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          // ignore: always_specify_types
          overrides: [readingLibraryProvider.overrideWith(_Shelf.new)],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.text('Latest').last).dx,
        lessThan(tester.getTopLeft(find.text('First').last).dx),
      );
      expect(find.text('42%'), findsNWidgets(2));
      await tester.tap(find.text('Latest').last);
      await tester.pumpAndSettle();
      expect(find.text('/reading/Latest'), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
      expect(find.text('绘本'), findsWidgets);
      await tester.drag(find.text('小说').last, const Offset(-310, 0));
      await tester.pumpAndSettle();
      expect(find.text('杂志'), findsWidgets);
      await tester.tap(find.text('课本').last);
      await tester.pumpAndSettle();
      expect(find.text('/reading/textbooks'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
