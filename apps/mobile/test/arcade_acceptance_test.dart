import 'dart:io';

import 'package:common_learn_english/config/theme/theme_logic.dart';
import 'package:common_learn_english/features/digital_human/presentation/oral_hub_screen.dart';
import 'package:common_learn_english/features/home/presentation/learning_dashboard_provider.dart';
import 'package:common_learn_english/features/onboarding/presentation/auth_guide_keys.dart';
import 'package:common_learn_english/features/shell/presentation/arcade.dart';
import 'package:common_learn_english/features/shell/presentation/door_screens.dart';
import 'package:common_learn_english/features/shell/presentation/watch_feed_screen.dart';
import 'package:common_learn_english/features/word_guard/presentation/forest_journal.dart';
import 'package:common_learn_english/features/word_guard/presentation/fx/mochu_media.dart';
import 'package:common_learn_english/features/word_guard/presentation/word_guard_collectibles_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'returning installs keep guide completion and acknowledge each build once',
    () async {
      final Directory dir = Directory.systemTemp.createTempSync(
        'arcade-launch-',
      );
      Hive.init(dir.path);
      await Hive.openBox<String>('prefs');
      addTearDown(() async {
        await Hive.close();
        dir.deleteSync(recursive: true);
      });
      void version(String code) => PackageInfo.setMockInitialValues(
        appName: 'test',
        packageName: 'test',
        version: '1.0',
        buildNumber: code,
        buildSignature: '',
      );
      version('1');
      await restoreLaunchNotices();
      expect(readSessionSplashDone(), isFalse);
      await markAuthSourceGuideCompleted();
      await rememberBetaNotice();
      await restoreLaunchNotices();
      expect(sessionBetaNoticeDismissed.value, isTrue);
      sessionBetaNoticeDismissed.value = false;
      version('2');
      await restoreLaunchNotices();
      expect(sessionBetaNoticeDismissed.value, isFalse);
    },
  );
  test(
    'conversation is separate from shadowing and survives serialization',
    () {
      final ProviderContainer c = ProviderContainer();
      addTearDown(c.dispose);
      c.read(learningActivityProvider.notifier).recordOralTurn();
      final LearningDailyRecord today = LearningActivityState.fromJson(
        c.read(learningActivityProvider).toJson(),
      ).today;
      expect(today.oralTurns, 1);
      expect(today.shadowingCount, 0);
      expect(forestTasks(today), isEmpty);
    },
  );
  test('pending reading ticks stay on the correct side of midnight', () {
    final ProviderContainer c = ProviderContainer();
    addTearDown(c.dispose);
    final DateTime now = DateUtils.dateOnly(DateTime.now());
    final LearningActivityNotifier activity = c.read(
      learningActivityProvider.notifier,
    );
    for (final DateTime at in <DateTime>[
      now.subtract(const Duration(seconds: 1)),
      now,
    ]) {
      activity.recordPlayDuration(
        duration: const Duration(milliseconds: 300),
        category: 'reading',
        occurredAt: at,
      );
    }
    activity.refreshLocalDay();
    expect(
      c.read(learningActivityProvider).today.readingStudyMilliseconds,
      300,
    );
    expect(
      c.read(learningActivityProvider).yesterday.readingStudyMilliseconds,
      300,
    );
  });
  test('two fast claims award once and respect the candy cap', () async {
    final ProviderContainer c = ProviderContainer();
    addTearDown(c.dispose);
    c.read(learningActivityProvider.notifier)
      ..recordPlayDuration(
        duration: const Duration(minutes: 2),
        category: 'reading',
      )
      ..recordPlayDuration(
        duration: const Duration(minutes: 2),
        category: 'vocab',
      );
    final WordGuardCollectiblesNotifier bag = c.read(
      wordGuardCollectiblesProvider.notifier,
    );
    bag.state = bag.state.copyWith(
      earnDayKey: c.read(learningActivityProvider).today.dayKey,
      candyEarnedToday: 39,
    );
    final int before = bag.state.candy;
    await Future.wait(<Future<String>>[bag.claimJournal(), bag.claimJournal()]);
    expect(bag.state.candy, before + 1);
    expect(bag.state.candyEarnedToday, 40);
    expect(
      bag.state.friendship.values.fold<int>(0, (int a, int b) => a + b),
      1,
    );
  });
  for (final Widget page in const <Widget>[
    WatchFeedScreen(),
    ReadDoorScreen(),
    OralHubScreen(),
    StudyDoorScreen(),
    PlayDoorScreen(),
    MineDoorScreen(),
  ]) {
    for (final Brightness mode in Brightness.values) {
      testWidgets('${page.runtimeType} $mode on narrow phone with large text', (
        WidgetTester tester,
      ) async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: ThemeData(brightness: mode),
              home: MediaQuery(
                data: const MediaQueryData(
                  size: Size(360, 800),
                  textScaler: TextScaler.linear(1.5),
                ),
                child: page,
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 350));
        final BuildContext context = tester.element(
          find.byType(ArcadeHero).first,
        );
        expect(context.arcade.dark, mode == Brightness.dark);
        final Finder pet = find.descendant(
          of: find.byType(ArcadeHero),
          matching: find.byType(ForestPortrait),
        );
        expect(pet, findsOneWidget);
        final String initial = tester.widget<ForestPortrait>(pet).id;
        await tester.tap(pet);
        await tester.pump();
        expect(tester.widget<ForestPortrait>(pet).id, isNot(initial));
        expect(
          tester.widget<ForestPortrait>(pet).id.split('_').first,
          initial.split('_').first,
        );
        expect(
          find.byKey(const ValueKey<String>('hub-growth')),
          findsOneWidget,
        );
        if (page is StudyDoorScreen) {
          expect(
            find.byKey(const ValueKey<String>('skill-/review')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey<String>('shortcut-/exam/errorbook')),
            findsOneWidget,
          );
        }
        if (page is MineDoorScreen) {
          await tester.tap(
            find.byKey(const ValueKey<String>('hub-appearance')),
          );
          await tester.pumpAndSettle();
          expect(find.text('跟随系统'), findsOneWidget);
          await tester.tap(
            find.widgetWithText(CheckedPopupMenuItem<ThemeMode>, '浅色'),
          );
          await tester.pumpAndSettle();
          expect(
            ProviderScope.containerOf(
              context,
              listen: false,
            ).read(themeLogicProvider).themeMode,
            ThemeMode.light,
          );
        }
        if (page is PlayDoorScreen) {
          expect(find.text('完成 3 次跟读'), findsOneWidget);
          expect(find.textContaining('今日糖果还可获得'), findsOneWidget);
        }
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 1));
      });
    }
  }
}
