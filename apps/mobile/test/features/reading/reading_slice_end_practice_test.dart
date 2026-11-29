import 'dart:io';

import 'package:common_learn_english/features/authentication/presentation/account_storage.dart';
import 'package:common_learn_english/features/reading/data/reading_slice_store.dart';
import 'package:common_learn_english/features/reading/domain/reading_doc.dart';
import 'package:common_learn_english/features/reading/domain/reading_slice_splitter.dart';
import 'package:common_learn_english/features/reading/presentation/reading_library_provider.dart';
import 'package:common_learn_english/features/reading/presentation/reading_slice_end_practice_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_ce/hive.dart';

class _FakeLibrary extends ReadingLibraryNotifier {
  _FakeLibrary(this.doc);
  final ReadingDoc doc;

  @override
  ReadingLibraryState build() =>
      ReadingLibraryState(userDocs: <ReadingDoc>[doc], ready: true);

  @override
  Future<void> updateProgress({
    required String docId,
    required int offsetChars,
    required double percent,
    bool? completed,
  }) async {}
}

String _paragraph(int words, String seed) => <String>[
  for (int i = 0; i < words; i++) i == words - 1 ? '$seed$i.' : '$seed$i',
].join(' ');

void main() {
  testWidgets('mock 16: header, 3 questions, nudge on skip, credit on submit', (
    WidgetTester tester,
  ) async {
    late Directory dir;
    await tester.runAsync(() async {
      dir = await Directory.systemTemp.createTemp('slice_practice_test');
      Hive.init(dir.path);
      await Hive.openBox<String>('prefs');
    });
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final ReadingDoc doc = ReadingDoc(
      id: 'oz',
      title: 'The Wizard of Oz',
      sourceType: ReadingSourceType.import,
      plainText: <String>[
        for (int i = 0; i < 40; i++) _paragraph(90, 'p$i'),
      ].join('\n\n'),
    );
    final int total = readingSeriesSlicesFor(doc).length;
    ReadingSlicePracticeOutcome? outcome;

    final GoRouter router = GoRouter(
      routes: <RouteBase>[
        GoRoute(
          path: '/',
          builder: (BuildContext c, GoRouterState s) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async {
                  outcome = await c.push<ReadingSlicePracticeOutcome>('/p');
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/p',
          builder: (BuildContext c, GoRouterState s) =>
              const ReadingSliceEndPracticeScreen(docId: 'oz', sliceIndex: 0),
        ),
      ],
    );

    final ProviderContainer container = ProviderContainer(
      overrides: [
        studyAccountProvider.overrideWithValue('t@example.com'),
        readingLibraryProvider.overrideWith(() => _FakeLibrary(doc)),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('本片完成 · 1/$total', findRichText: true),
      findsOneWidget,
    );
    expect(find.text('提交并结束今日阅读'), findsOneWidget);
    expect(find.text('今日练习'), findsOneWidget);
    // Three numbered questions.
    for (final String n in const <String>['1', '2', '3']) {
      expect(find.text(n), findsWidgets);
    }

    // 强引导: submitting with unanswered questions nudges first.
    await tester.tap(find.byKey(const Key('reading-slice-submit')));
    await tester.pumpAndSettle();
    expect(find.textContaining('还有 3 题没做'), findsOneWidget);
    await tester.tap(find.text('继续做题'));
    await tester.pumpAndSettle();
    expect(container.read(readingSliceProvider)['oz'], isNull);

    // Skip → quota credited, slice done, screen closes with `done`.
    await tester.tap(find.byKey(const Key('reading-slice-submit')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('跳过并结束'));
    // Hive writes are real I/O chained through several awaits: alternate
    // real time and fake-async pumps until the screen has popped.
    for (int i = 0; i < 20 && outcome == null; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
    expect(outcome, ReadingSlicePracticeOutcome.done);
    expect(container.read(readingSliceProvider)['oz']!.completed, 1);

    // Hive is left open on purpose: closing it waits on in-flight writes that
    // need the fake-async zone. The temp dir is per-run and each test file
    // runs in its own isolate.
  });
}
