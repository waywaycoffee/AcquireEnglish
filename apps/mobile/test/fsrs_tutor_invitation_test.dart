import 'dart:async';
import 'dart:typed_data';

import 'package:common_learn_english/features/ai_tutor/presentation/fsrs_tutor_invitation.dart';
import 'package:common_learn_english/features/ai_tutor/presentation/fsrs_tutor_lesson.dart';
import 'package:common_learn_english/features/ai_tutor/presentation/tutor_duration.dart';
import 'package:common_learn_english/features/authentication/presentation/account_storage.dart';
import 'package:common_learn_english/features/daily_review/domain/daily_review.dart';
import 'package:common_learn_english/features/daily_review/presentation/daily_review_provider.dart';
import 'package:common_learn_english/features/settings/presentation/settings_provider.dart';
import 'package:common_learn_english/features/shared/presentation/global_back_bubble.dart';
import 'package:common_learn_english/router/rail_branch_stack.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:riverpod/misc.dart' show Override;

class _Settings extends LearningSettingsNotifier {
  @override
  LearningSettingsState build() => LearningSettingsState.defaults();
}

void main() {
  late DateTime today;
  late int opens;
  const Duration pause = Duration(seconds: 1);

  setUp(() async {
    await Hive.openBox<String>('prefs', bytes: Uint8List(0));
    today = DateTime(2026, 12, 31, 15);
    opens = 0;
  });

  tearDown(() async {
    await Hive.close();
  });

  Future<void> home(
    WidgetTester tester, {
    String account = 'one',
    int count = minFsrsTutorItems,
    bool visible = true,
  }) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          studyAccountProvider.overrideWithValue(account),
          fsrsTutorCountProvider.overrideWithValue(count),
          learningSettingsProvider.overrideWith(_Settings.new),
        ],
        child: MaterialApp(
          navigatorObservers: <NavigatorObserver>[appRouteStackProbe],
          home: RailBranchActive(
            active: visible,
            child: Scaffold(
              body: FsrsTutorInvitation(
                now: () => today,
                openLesson: (_) async {
                  opens++;
                },
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(pause);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'waits for review data and an active home, then enters only on consent',
    (WidgetTester tester) async {
      await home(tester, count: 0);
      expect(find.text('一起复习'), findsNothing);
      await home(tester, count: minFsrsTutorItems - 1);
      await home(tester, visible: false);
      expect(find.text('一起复习'), findsNothing);
      await home(tester);
      expect(find.text('一起复习'), findsOneWidget);
      expect(opens, 0);
      await tester.tap(find.text('一起复习'));
      await tester.pumpAndSettle();
      expect(opens, 1);
      await home(tester);
      expect(find.text('一起复习'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'the four durations fit a small screen and persist independently per account',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await home(tester);
      ProviderContainer learner() => ProviderScope.containerOf(
        tester.element(find.byType(FsrsTutorInvitation)),
        listen: false,
      );
      expect(learner().read(tutorMinutesProvider), 15);
      for (final int minutes in [5, 10, 15, 20]) {
        await tester.tap(find.text('$minutes'));
        await tester.pumpAndSettle();
        expect(learner().read(tutorMinutesProvider), minutes);
        expect(opens, 0);
      }
      await tester.tap(find.text('一起复习'));
      await tester.pumpAndSettle();
      expect(opens, 1);
      await tester.pumpWidget(const SizedBox.shrink());
      today = DateTime(2027);
      await home(tester, account: 'two');
      expect(learner().read(tutorMinutesProvider), 15);
      await tester.tap(find.text('5'));
      await tester.pumpAndSettle();
      await home(tester);
      await home(tester);
      expect(learner().read(tutorMinutesProvider), 20);
      learner().read(tutorMinutesProvider.notifier).select(25);
      expect(learner().read(tutorMinutesProvider), 20);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  for (final resume in [false, true]) {
    testWidgets(
      'refresh exhausted new quota on ${resume ? 'resume' : 'midnight'} without a grade',
      (WidgetTester tester) async {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        final sources = [
          for (final word in ['red', 'blue', 'green', 'pink', 'white'])
            ReviewSource(
              key: 'entry:$word:speak',
              kind: ReviewKind.word,
              question: word,
              answer: '',
              english: word,
              chinese: '',
              sourceLabel: '外教伴读',
              origin: 'favorite',
            ),
        ];
        final initial = DailyReviewState(
          days: {reviewDayKey(today): const ReviewDay(newLearned: 20)},
        ).synchronize(sources, today);
        await ReviewRepository(account: 'one').save(initial);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              studyAccountProvider.overrideWithValue('one'),
              reviewClockProvider.overrideWithValue(() => today),
              reviewSourcesProvider.overrideWithValue(sources),
              learningSettingsProvider.overrideWith(_Settings.new),
            ],
            child: MaterialApp(
              home: Scaffold(body: FsrsTutorInvitation(now: () => today)),
            ),
          ),
        );
        await tester.pump(pause);
        await tester.pumpAndSettle();
        expect(find.text('一起复习'), findsNothing);
        today = DateTime(2027);
        if (resume) {
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.paused,
          );
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
          await tester.pump();
        } else {
          await tester.pump(const Duration(hours: 9));
        }
        await tester.pump(pause);
        await tester.pumpAndSettle();
        expect(find.text('一起复习'), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets(
    'switching accounts closes a pending invitation without carrying consent',
    (WidgetTester tester) async {
      await home(tester);
      expect(find.text('一起复习'), findsOneWidget);
      await home(tester, account: 'two', count: 0);
      expect(find.text('一起复习'), findsNothing);
      expect(opens, 0);
      await home(tester, account: 'two');
      expect(find.text('一起复习'), findsOneWidget);
      await tester.tap(find.text('一起复习'));
      await tester.pumpAndSettle();
      expect(opens, 1);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'home branch opens the lesson in its own navigator after root dialog closes',
    (WidgetTester tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final GlobalKey<NavigatorState> rail = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            studyAccountProvider.overrideWithValue('learner'),
            fsrsTutorCountProvider.overrideWithValue(minFsrsTutorItems),
            learningSettingsProvider.overrideWith(_Settings.new),
          ],
          child: MaterialApp(
            navigatorObservers: <NavigatorObserver>[appRouteStackProbe],
            home: RailBranchStack(
              index: 0,
              children: <Widget>[
                Navigator(
                  key: rail,
                  onGenerateRoute: (_) => MaterialPageRoute<void>(
                    builder: (_) => Scaffold(
                      body: FsrsTutorInvitation(
                        now: () => today,
                        openLesson: (BuildContext context) async {
                          await Navigator.of(context).push<void>(
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  const Scaffold(body: Text('私教复习课堂')),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump(pause);
      await tester.pumpAndSettle();
      await tester.tap(find.text('一起复习'));
      await tester.pumpAndSettle();
      expect(find.text('私教复习课堂'), findsOneWidget);
      expect(rail.currentState!.canPop(), isTrue);
      rail.currentState!.pop();
      await tester.pumpAndSettle();
      await tester.pump(pause);
      expect(find.text('一起复习'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'a decline survives remount, is per learner, and expires next local day',
    (WidgetTester tester) async {
      await home(tester);
      await tester.tap(find.text('今天不用'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
      await home(tester);
      expect(find.text('一起复习'), findsNothing);
      await home(tester, account: 'two');
      expect(find.text('一起复习'), findsOneWidget);
      await tester.tapAt(const Offset(4, 4));
      await tester.pumpAndSettle();
      await home(tester, account: 'two');
      expect(find.text('一起复习'), findsNothing);
      today = DateTime(2027);
      await home(tester);
      expect(find.text('一起复习'), findsOneWidget);
      expect(opens, 0);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'no guest prompt and no interruption while another dialog is open',
    (WidgetTester tester) async {
      await home(tester, account: '');
      expect(find.text('一起复习'), findsNothing);
      final BuildContext host = tester.element(
        find.byType(FsrsTutorInvitation),
      );
      unawaited(
        showDialog<void>(
          context: host,
          builder: (BuildContext context) => AlertDialog(
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('结束录音'),
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      await home(tester);
      expect(find.text('一起复习'), findsNothing);
      await tester.tap(find.text('结束录音'));
      await tester.pumpAndSettle();
      await tester.pump(pause);
      await tester.pumpAndSettle();
      expect(find.text('一起复习'), findsOneWidget);
      expect(opens, 0);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
