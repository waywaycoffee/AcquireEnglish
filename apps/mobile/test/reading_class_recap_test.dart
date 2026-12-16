import 'dart:io';

import 'package:common_learn_english/features/authentication/presentation/account_storage.dart';
import 'package:common_learn_english/features/reading/data/reading_class_recap.dart';
import 'package:common_learn_english/features/reading/data/reading_learning_memory.dart';
import 'package:common_learn_english/features/reading/domain/companion_review.dart';
import 'package:common_learn_english/features/reading/presentation/reading_memory_sheet.dart';
import 'package:common_learn_english/features/reading/presentation/reading_recent_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/misc.dart' show Override;

void main() {
  late Directory dir;
  late DateTime time;
  ReadingClassRecaps store(String account) => ReadingClassRecaps(
    companionKey(<String>['account', account]),
    cache: () async => dir,
    now: () => time,
  );
  Future<void> say(
    String line, {
    String title = 'At the Lake',
    bool child = false,
  }) => store(
    'one',
  ).append(bookId: title, title: title, text: line, child: child);

  setUp(() {
    dir = Directory.systemTemp.createTempSync('reading-recaps-');
    time = DateTime(2026, 12, 15, 15);
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test(
    'opt in only, isolate accounts and keep turns ordered across writes',
    () async {
      await say('ignored');
      expect((await store('one').read()).enabled, isFalse);
      expect(dir.listSync(), isEmpty);
      await store('one').setEnabled(true);
      await Future.wait(<Future<void>>[
        say('What color is the boat?'),
        say('Yellow.', child: true),
        say('What color is the boat?'),
      ]);
      final List<RecapLine> lines = (await store(
        'one',
      ).read()).classes.single.lines;
      expect(lines.map((RecapLine l) => l.child), <bool>[false, true, false]);
      expect(lines.first.text, lines.last.text);
      expect(lines[1].text, 'Yellow.');
      expect((await store('two').read()).enabled, isFalse);
      expect((await store('two').read()).classes, isEmpty);
      await store('two').setEnabled(true);
      await Future.wait(<Future<void>>[
        say('before clear'),
        store('one').setEnabled(false),
        say('after opt out'),
      ]);
      expect((await store('one').read()).classes, isEmpty);
      expect((await store('two').read()).enabled, isTrue);
      expect(dir.listSync(), hasLength(1));
    },
  );

  test(
    'per-line seven day expiry, time-based sessions and hard limits',
    () async {
      await store('one').setEnabled(true);
      await say('expired now');
      time = time.add(const Duration(minutes: 10));
      await say('still here');
      time = time
          .add(const Duration(days: 7))
          .subtract(const Duration(minutes: 10));
      expect(
        (await store('one').read()).classes.single.lines.single.text,
        'still here',
      );
      expect(
        (dir.listSync().single as File).readAsStringSync(),
        isNot(contains('expired now')),
      );
      await say('new session');
      expect((await store('one').read()).classes, hasLength(2));
      for (int i = 0; i < 6; i++) {
        await say('from $i', title: 'book $i');
      }
      for (int i = 0; i < 43; i++) {
        await say('word $i', title: 'book 5');
      }
      final RecapState state = await store('one').read();
      expect(state.classes, hasLength(5));
      expect(state.classes.first.lines, hasLength(40));
      expect(state.classes.first.lines.first.text, 'word 3');
      await store('one').clear();
      expect((await store('one').read()).enabled, isTrue);
      expect((await store('one').read()).classes, isEmpty);
    },
  );

  testWidgets(
    'local recent titles close on a learner change, and progress identifies actual questions',
    (WidgetTester tester) async {
      final StateProvider<String> account = StateProvider<String>(
        (Ref ref) => 'one',
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            studyAccountProvider.overrideWith((Ref ref) => ref.watch(account)),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Consumer(
                builder: (BuildContext context, WidgetRef ref, Widget? _) =>
                    TextButton(
                      onPressed: () async {
                        await ref
                            .read(readingRecentProvider.notifier)
                            .record(
                              ReadingRecentItem(
                                kind: ReadingRecentKind.pictureBook,
                                bookId: 'raz-1',
                                title: 'At the Lake',
                                openedAtMs: time.millisecondsSinceEpoch,
                              ),
                            );
                        if (context.mounted) {
                          await showReadingMemory(
                            context,
                            const ReadingProfile.empty(),
                            '',
                            currentTitle: 'At the Lake',
                            currentLesson: const <String, Object>{
                              'stage': 'story',
                              'recent': <String>['What do you see?'],
                            },
                          );
                        }
                      },
                      child: const Text('open'),
                    ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('本节进度与练习题'));
      await tester.pumpAndSettle();
      expect(find.text('What do you see?'), findsOneWidget);
      await tester.tap(find.text('最近绘本与课堂回顾'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.text('At the Lake'), findsOneWidget);
      expect(find.text('12 月 15 日 15:00'), findsOneWidget);
      ProviderScope.containerOf(
        tester.element(find.text('At the Lake')),
        listen: false,
      ).read(account.notifier).state = 'two';
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.text('At the Lake'), findsNothing);
      expect(find.textContaining('账号已切换'), findsNWidgets(2));
    },
  );
}
