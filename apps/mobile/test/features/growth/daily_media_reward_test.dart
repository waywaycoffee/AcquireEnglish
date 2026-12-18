import 'dart:io';

import 'package:common_learn_english/features/authentication/presentation/account_storage.dart';
import 'package:common_learn_english/features/daily_path/data/today_journey_store.dart';
import 'package:common_learn_english/features/growth/presentation/growth_badge_controller.dart';
import 'package:common_learn_english/features/growth/presentation/growth_badge_host.dart';
import 'package:common_learn_english/features/home/presentation/learning_dashboard_provider.dart';
import 'package:common_learn_english/router/app_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_ce/hive.dart';

class _EmptyBadgeController extends GrowthBadgeController {
  @override
  GrowthBadgeUiState build() => const GrowthBadgeUiState();
}

void main() {
  testWidgets('media rewards appear at the daily time goal, not on open', (
    WidgetTester tester,
  ) async {
    await tester.runAsync(() async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'media_reward_widget_test',
      );
      addTearDown(() async {
        await Hive.close();
        await directory.delete(recursive: true);
      });
      Hive.init(directory.path);
      await Hive.openBox<String>('prefs');
      await TodayJourneyStore('learner', DateTime.now()).saveQuotas(
        videoMinutes: 10,
        vocabCount: 20,
        readingWords: 500,
        readingMinutes: 10,
      );
    });

    final GoRouter router = GoRouter(
      routes: <RouteBase>[
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: Text('media')),
        ),
      ],
    );
    addTearDown(router.dispose);
    final ProviderContainer container = ProviderContainer(
      overrides: [
        goRouterProvider.overrideWith((_) => router),
        studyAccountProvider.overrideWithValue('learner'),
        growthBadgeControllerProvider.overrideWith(_EmptyBadgeController.new),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          builder: (BuildContext context, Widget? child) =>
              GrowthBadgeHost(child: child!),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final StudyTimeUpdates updates = container.read(
      studyTimeUpdateProvider.notifier,
    );
    final LearningDailyRecord empty = LearningDailyRecord.empty('today');
    final LearningDailyRecord short = empty.copyWith(
      videoStudyMilliseconds: 599000,
      readingStudyMilliseconds: 599000,
    );
    updates.record((at: DateTime.now(), before: empty, after: empty));
    updates.record((at: DateTime.now(), before: empty, after: short));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);

    final LearningDailyRecord readingComplete = short.copyWith(
      readingStudyMilliseconds: 600000,
    );
    final LearningDailyRecord bothComplete = readingComplete.copyWith(
      videoStudyMilliseconds: 600000,
    );

    for (final (String title, bool isReading) in <(String, bool)>[
      ('今日阅读达标', true),
      ('今日视频达标', false),
    ]) {
      await tester.runAsync(() async {
        updates.record((
          at: DateTime.now(),
          before: isReading ? short : readingComplete,
          after: isReading ? readingComplete : bothComplete,
        ));
        // Allow the shared presenter and Hive to complete outside fake time.
        await Future<void>.delayed(const Duration(milliseconds: 150));
      });
      await tester.pumpAndSettle();
      expect(find.text(title), findsOneWidget);
      await tester.tap(find.text('完成'));
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 350)),
      );
    }

    updates.record((
      at: DateTime.now(),
      before: bothComplete,
      after: bothComplete.copyWith(
        videoStudyMilliseconds: 660000,
        readingStudyMilliseconds: 660000,
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
