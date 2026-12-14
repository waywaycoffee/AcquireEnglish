import 'dart:io';


import 'package:common_learn_english/features/daily_review/presentation/syllabus_overlap_dialog.dart';
import 'package:common_learn_english/features/exam/domain/exam_profile.dart';
import 'package:common_learn_english/features/exam/presentation/exam_profile_provider.dart';
import 'package:common_learn_english/features/learner_model/presentation/learner_skill_profile_provider.dart';
import 'package:common_learn_english/features/sync/data/acquire_api_client.dart';
import 'package:common_learn_english/features/words/domain/server_syllabus_catalog.dart';
import 'package:common_learn_english/features/words/domain/syllabus_book.dart';
import 'package:common_learn_english/features/words/presentation/syllabus_books_provider.dart';
import 'package:common_learn_english/features/words/presentation/syllabus_books_screen.dart';
import 'package:common_learn_english/features/words/presentation/widgets/goal_shelves_widgets.dart';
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

class _SupersededBooks extends _FakeBooks {
  @override
  Future<bool> setActiveBook(String bookId) async {
    state = state.copyWith(activeBookId: 'cet6');
    return true;
  }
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
  testWidgets('superseded book selection does not seed a stale session', (
    WidgetTester tester,
  ) async {
    late WidgetRef owner;
    await tester.pumpWidget(
      ProviderScope(
        // ignore: always_specify_types
        overrides: [syllabusBooksProvider.overrideWith(_SupersededBooks.new)],
        child: Consumer(builder: (BuildContext context, WidgetRef ref, Widget? child) {
          owner = ref;
          return const SizedBox();
        }),
      ),
    );
    final SyllabusBook book = owner.read(syllabusBooksProvider).bookById('cet4')!;
    expect(await activateBookWithOverlap(owner, book), isNull);
    expect(owner.read(syllabusBooksProvider).activeBookId, 'cet6');
  });

  testWidgets('active book can seed reviews with the adaptive learner profile loaded', (
    WidgetTester tester,
  ) async {
    late WidgetRef owner;
    await tester.pumpWidget(
      ProviderScope(
        // ignore: always_specify_types
        overrides: [syllabusBooksProvider.overrideWith(_FakeBooks.new)],
        child: Consumer(builder: (BuildContext context, WidgetRef ref, Widget? child) {
          owner = ref;
          ref.watch(learnerSkillProfileProvider);
          return const SizedBox();
        }),
      ),
    );
    final SyllabusBook book = owner.read(syllabusBooksProvider).bookById('cet4')!;
    expect(await activateBookWithOverlap(owner, book), isNotNull);
    await tester.pumpAndSettle();
    expect(owner.read(syllabusBooksProvider).activeBookId, 'cet4');
  });

  test('regression: picker sources have no left category rail', () {
    for (final String f in <String>[
      'lib/features/words/presentation/syllabus_books_screen.dart',
      'lib/features/words/presentation/widgets/goal_shelves_widgets.dart',
    ]) {
      expect(File(f).readAsStringSync(), isNot(contains('VocabPickerRail')));
    }
  });

  for (final Brightness b in Brightness.values) {
    testWidgets('goal hero + pills + shelves, no left rail ($b)', (
      WidgetTester tester,
    ) async {
      await _pump(tester, brightness: b);
      expect(find.byType(GoalHero), findsOneWidget);
      expect(find.textContaining('已学 30%'), findsOneWidget);
      expect(find.text('继续背词'), findsNothing); // selectForStudy → 选这本
      expect(find.text('选这本'), findsOneWidget);
      expect(find.byType(GoalPills), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('vocab-picker-rail')),
        findsNothing,
      );
      expect(find.text('为你推荐'), findsOneWidget);
      // 为你推荐 previews every non-empty category; 全部 N 本 on each shelf.
      expect(card('cet4'), findsOneWidget);
      expect(card('cet6'), findsOneWidget);
      expect(find.text('适合你 · 大学'), findsOneWidget);
      expect(find.text('全部 2 本 ›'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('hero shows 继续背词 outside select mode', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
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
          theme: ThemeData(brightness: Brightness.dark),
          home: const SyllabusBooksScreen(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('继续背词'), findsOneWidget);
  });

  testWidgets(
    'downloaded active card shows check + progress; others download',
    (WidgetTester tester) async {
      await _pump(tester);
      expect(
        find.byKey(const ValueKey<String>('vocab-progress-cet4')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('vocab-progress-cet6')),
        findsNothing,
      );
      final Icon check = tester.widget<Icon>(
        find.descendant(
          of: find.byKey(const ValueKey<String>('vocab-badge-cet4')),
          matching: find.byType(Icon),
        ),
      );
      expect(check.icon, Icons.check_rounded);
      final Icon down = tester.widget<Icon>(
        find.descendant(
          of: find.byKey(const ValueKey<String>('vocab-badge-cet6')),
          matching: find.byType(Icon),
        ),
      );
      expect(down.icon, Icons.arrow_downward_rounded);
    },
  );

  testWidgets('pills switch category; 全部 N 本 jumps to its pill', (
    WidgetTester tester,
  ) async {
    await _pump(tester);
    // Pills: 为你推荐, 大学, 出国 (only non-empty categories).
    await tester.tap(find.byKey(const ValueKey<String>('vocab-pill-2')));
    await tester.pump();
    expect(card('gre'), findsOneWidget);
    expect(card('cet6'), findsNothing);

    await tester.tap(find.byKey(const ValueKey<String>('vocab-pill-0')));
    await tester.pump();
    expect(card('cet6'), findsOneWidget);
    // 「全部 1 本 ›」 on the 出国 shelf is hidden (n<=2 on its own page) but the
    // recommend preview always offers it.
    await tester.ensureVisible(
      find.byKey(const ValueKey<String>('vocab-shelf-all-出国')),
    );
    await tester.tap(find.byKey(const ValueKey<String>('vocab-shelf-all-出国')));
    await tester.pump();
    expect(card('gre'), findsOneWidget);
    expect(card('cet6'), findsNothing);
  });

  testWidgets('search icon opens search spanning all categories', (
    WidgetTester tester,
  ) async {
    await _pump(tester);
    expect(
      find.byKey(const ValueKey<String>('vocab-picker-search')),
      findsNothing,
    );
    await tester.tap(find.byIcon(Icons.search_rounded));
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey<String>('vocab-picker-search')),
      'gre',
    );
    await tester.pump();
    expect(card('gre'), findsOneWidget);
    expect(card('cet6'), findsNothing);
    await tester.enterText(
      find.byKey(const ValueKey<String>('vocab-picker-search')),
      'zzzz',
    );
    await tester.pump();
    expect(find.text('没有匹配的词书'), findsOneWidget);
  });
}
