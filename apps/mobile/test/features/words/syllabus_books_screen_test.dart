import 'package:common_learn_english/features/exam/domain/exam_profile.dart';
import 'package:common_learn_english/features/exam/presentation/exam_profile_provider.dart';
import 'package:common_learn_english/features/words/domain/server_syllabus_catalog.dart';
import 'package:common_learn_english/features/words/domain/syllabus_book.dart';
import 'package:common_learn_english/features/words/presentation/syllabus_books_provider.dart';
import 'package:common_learn_english/features/words/presentation/syllabus_books_screen.dart';
import 'package:common_learn_english/features/words/presentation/widgets/goal_shelves_widgets.dart';
import 'package:common_learn_english/features/sync/data/acquire_api_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeApi implements AcquireApiClient {
  @override
  Future<ServerSyllabusCatalog> fetchSyllabusCatalog({
    SyllabusBookKind? kind,
    bool refresh = false,
  }) async => ServerSyllabusCatalog(
    count: 3,
    items: <ServerSyllabusCatalogItem>[
      _item('cet4', '四级核心词汇', 'CET-4', 4500),
      _item('cet6', '六级高频词汇', 'CET-6', 5200),
      _item('gre', 'GRE 红宝书', 'GRE', 7500),
    ],
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

ServerSyllabusCatalogItem _item(String id, String title, String tag, int n) =>
    ServerSyllabusCatalogItem(
      id: id,
      title: title,
      kind: SyllabusBookKind.word,
      examTag: tag,
      disclaimer: '',
      wordCount: n,
      url: 'https://example.test/$id',
    );

class _FakeBooks extends SyllabusBooksNotifier {
  @override
  SyllabusBooksState build() => SyllabusBooksState(
    builtin: <SyllabusBook>[
      SyllabusBook(
        id: 'cet4',
        title: '四级核心词汇',
        examTag: 'CET-4',
        words: List<SyllabusWord>.generate(
          10,
          (int i) => SyllabusWord(word: 'w$i'),
        ),
      ),
    ],
    activeBookId: 'cet4',
    learnedByBook: <String, Set<String>>{
      'cet4': <String>{'w0', 'w1', 'w2'},
    },
    ready: true,
  );
}

class _FakeExam extends ExamProfileNotifier {
  @override
  ExamProfile build() => const ExamProfile();
}

Future<void> _pump(
  WidgetTester tester, {
  Brightness brightness = Brightness.dark,
  Size size = const Size(390, 844),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      // ignore: always_specify_types
      overrides: [
        acquireApiClientProvider.overrideWithValue(_FakeApi()),
        syllabusBooksProvider.overrideWith(_FakeBooks.new),
        examProfileProvider.overrideWith(_FakeExam.new),
      ],
      child: MaterialApp(
        theme: ThemeData(brightness: brightness),
        home: const SyllabusBooksScreen(selectForStudy: true),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump(const Duration(milliseconds: 50));
}

Finder card(String id) => find.byKey(ValueKey<String>('vocab-card-$id'));

void main() {
  for (final Brightness b in Brightness.values) {
    testWidgets('hero + left rail + shelves render ($b)', (
      WidgetTester tester,
    ) async {
      await _pump(tester, brightness: b);
      expect(
        find.byKey(const ValueKey<String>('vocab-picker-hero')),
        findsOneWidget,
      );
      expect(find.textContaining('30%'), findsOneWidget);
      expect(find.byType(GoalRail), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('vocab-picker-pills')),
        findsNothing,
      );
      // Default rail = 大学 → CET shelf cards.
      expect(card('cet4'), findsOneWidget);
      expect(card('cet6'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('vocab-picker-search')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('active downloaded card: check + progress; others: download', (
    WidgetTester tester,
  ) async {
    await _pump(tester);
    expect(
      find.byKey(const ValueKey<String>('vocab-progress-cet4')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('vocab-progress-cet6')),
      findsNothing,
    );
    Icon badge(String id) => tester.widget<Icon>(
      find.descendant(
        of: find.byKey(ValueKey<String>('vocab-badge-$id')),
        matching: find.byType(Icon),
      ),
    );
    expect(badge('cet4').icon, Icons.check_rounded);
    expect(badge('cet6').icon, Icons.arrow_downward_rounded);
  });

  testWidgets('rail switches category; 我的 lists local books', (
    WidgetTester tester,
  ) async {
    await _pump(tester);
    expect(card('gre'), findsNothing);
    // 出国 = rail slot 9.
    await tester.tap(find.byKey(const ValueKey<String>('vocab-rail-9')));
    await tester.pump();
    expect(card('gre'), findsOneWidget);
    expect(card('cet6'), findsNothing);

    await tester.tap(find.byKey(const ValueKey<String>('vocab-rail-0')));
    await tester.pump();
    expect(card('cet4'), findsOneWidget);
    expect(card('gre'), findsNothing);
  });

  testWidgets('search spans all categories and shows empty state', (
    WidgetTester tester,
  ) async {
    await _pump(tester);
    final Finder field = find.byKey(
      const ValueKey<String>('vocab-picker-search'),
    );
    await tester.enterText(field, 'gre');
    await tester.pump();
    expect(card('gre'), findsOneWidget);
    expect(card('cet6'), findsNothing);
    await tester.enterText(field, 'zzzz');
    await tester.pump();
    expect(find.text('没有匹配的词书'), findsOneWidget);
  });

  testWidgets('wide layout (tablet) still renders without overflow', (
    WidgetTester tester,
  ) async {
    await _pump(tester, size: const Size(1100, 800));
    expect(find.byType(GoalRail), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
