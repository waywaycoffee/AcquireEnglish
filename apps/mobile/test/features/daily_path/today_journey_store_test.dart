import 'dart:io';

import 'package:common_learn_english/features/daily_path/data/today_journey_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

void main() {
  test(
    'time goals cross only at the configured minute and are claimed by track and day',
    () async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'time_goal_test',
      );
      addTearDown(() async {
        await Hive.close();
        await directory.delete(recursive: true);
      });
      Hive.init(directory.path);
      await Hive.openBox<String>('prefs');

      final DateTime date = DateTime(2026, 12, 31);
      final TodayJourneyStore store = TodayJourneyStore('learner', date);
      await store.saveQuotas(
        videoMinutes: 10,
        vocabCount: 20,
        readingWords: 500,
        readingMinutes: 10,
      );
      final TodayStudyPlan plan = TodayJourneyStore('learner', date).studyPlan;
      for (final TodayStudyTrack track in [
        TodayStudyTrack.video,
        TodayStudyTrack.reading,
      ]) {
        expect(plan.crossedTimeGoal(track, 0, 0), isFalse);
        expect(plan.crossedTimeGoal(track, 0, 599999), isFalse);
        expect(plan.crossedTimeGoal(track, 599999, 600000), isTrue);
        expect(plan.crossedTimeGoal(track, 600000, 600001), isFalse);
        expect(await store.claimTimeGoalReward(track), isTrue);
        expect(
          await TodayJourneyStore('learner', date).claimTimeGoalReward(track),
          isFalse,
        );
        expect(
          await TodayJourneyStore('other', date).claimTimeGoalReward(track),
          isTrue,
        );
        expect(
          await TodayJourneyStore(
            'learner',
            DateTime(2027),
          ).claimTimeGoalReward(track),
          isTrue,
        );
      }

      final TodayJourneyStore tomorrow = TodayJourneyStore(
        'learner',
        DateTime(2027),
      );
      await store.copyQuotasTo(tomorrow);
      expect(tomorrow.studyPlan.readingMinutes, 10);
      await tomorrow.saveQuotas(
        videoMinutes: 0,
        vocabCount: 20,
        readingWords: 500,
        readingMinutes: 0,
      );
      expect(
        tomorrow.studyPlan.crossedTimeGoal(TodayStudyTrack.video, 0, 600000),
        isFalse,
      );
      expect(
        tomorrow.studyPlan.crossedTimeGoal(TodayStudyTrack.reading, 0, 600000),
        isFalse,
      );
    },
  );

  test(
    'the next day keeps the chosen activity and starts with review',
    () async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'today_journey_test',
      );
      addTearDown(() async {
        await Hive.close();
        await directory.delete(recursive: true);
      });
      Hive.init(directory.path);
      await Hive.openBox<String>('prefs');

      final DateTime today = DateTime(2026, 12, 31);
      final DateTime tomorrow = DateTime(2027, 1, 1);
      const JourneyActivity video = (
        route: '/episodes/42',
        title: 'Travel',
        durationMinutes: 12,
      );
      final TodayJourneyStore journey = TodayJourneyStore('learner', today);

      await journey.saveSelectedMaterial(TodayStudyTrack.video, video);
      const JourneyActivity reading = (
        route: '/reading/book',
        title: 'Book',
        durationMinutes: 0,
      );
      await journey.saveSelectedMaterial(TodayStudyTrack.reading, reading);
      expect(journey.selectedMaterial(TodayStudyTrack.video), video);
      expect(journey.selectedMaterial(TodayStudyTrack.reading), reading);
      expect(journey.activity, isNull);
      expect(
        TodayJourneyStore(
          'learner',
          tomorrow,
        ).selectedMaterial(TodayStudyTrack.video),
        isNull,
      );

      expect(journey.learningOrder, TodayLearningStep.values);
      await journey.saveLearningOrder(<TodayLearningStep>[
        TodayLearningStep.reading,
        TodayLearningStep.newWords,
        TodayLearningStep.video,
        TodayLearningStep.reviewWords,
        TodayLearningStep.photoChat,
      ]);
      expect(
        TodayJourneyStore('learner', today).learningOrder.first,
        TodayLearningStep.reading,
      );
      expect(
        TodayJourneyStore('learner', tomorrow).learningOrder,
        TodayLearningStep.values,
      );
      expect(journey.stage, JourneyStage.review);
      await journey.saveStage(JourneyStage.learn);
      await journey.saveActivity(video);
      expect(journey.stage, JourneyStage.learn);

      await journey.saveStage(JourneyStage.tomorrow);
      await TodayJourneyStore(
        'learner',
        tomorrow,
      ).saveActivity(video, planned: true, reason: '接着第4集');
      await journey.saveStage(JourneyStage.done);
      await Hive.close();
      await Hive.openBox<String>('prefs');

      expect(TodayJourneyStore('learner', today).stage, JourneyStage.done);
      final TodayJourneyStore resumed = TodayJourneyStore('learner', tomorrow);
      expect(resumed.stage, JourneyStage.review);
      expect(resumed.activity, video);
      expect(resumed.planned, isTrue);
      expect(resumed.pausedExplicitly, isFalse);
      expect(resumed.reason, '接着第4集');
      expect(TodayJourneyStore('other', tomorrow).activity, isNull);
    },
  );

  test('planned and pausedExplicitly stay distinct', () async {
    final Directory directory = await Directory.systemTemp.createTemp(
      'today_journey_flags',
    );
    addTearDown(() async {
      await Hive.close();
      await directory.delete(recursive: true);
    });
    Hive.init(directory.path);
    await Hive.openBox<String>('prefs');

    final TodayJourneyStore store = TodayJourneyStore(
      'learner',
      DateTime(2026, 3, 1),
    );
    await store.saveActivity(
      (route: '/episodes/1', title: '第 1 集', durationMinutes: 0),
      planned: true,
      reason: '按水平排好了',
    );
    expect(store.planned, isTrue);
    expect(store.pausedExplicitly, isFalse);
    expect(store.reason, '按水平排好了');

    await store.saveActivity((
      route: '/episodes/1',
      title: '第 1 集',
      durationMinutes: 0,
    ), pausedExplicitly: true);
    expect(store.pausedExplicitly, isTrue);
    expect(store.planned, isFalse);
    expect(store.reason, isNull);
  });

  test('oral intro flag persists for the day', () async {
    final Directory directory = await Directory.systemTemp.createTemp(
      'today_oral_intro',
    );
    addTearDown(() async {
      await Hive.close();
      await directory.delete(recursive: true);
    });
    Hive.init(directory.path);
    await Hive.openBox<String>('prefs');

    final TodayJourneyStore store = TodayJourneyStore(
      'learner',
      DateTime(2026, 3, 1),
    );
    expect(store.oralIntroDone, isFalse);
    await store.markOralIntroDone();
    expect(store.oralIntroDone, isTrue);
  });

  test('quotas and progress track three study rails', () async {
    final Directory directory = await Directory.systemTemp.createTemp(
      'today_journey_quotas',
    );
    addTearDown(() async {
      await Hive.close();
      await directory.delete(recursive: true);
    });
    Hive.init(directory.path);
    await Hive.openBox<String>('prefs');

    final TodayJourneyStore store = TodayJourneyStore(
      'learner',
      DateTime(2026, 11, 26),
    );
    expect(store.studyPlan.quotasConfigured, isFalse);

    await store.saveQuotas(videoMinutes: 20, vocabCount: 10, readingWords: 0);
    TodayStudyPlan plan = store.studyPlan;
    expect(plan.quotasConfigured, isTrue);
    expect(plan.videoMinutes, 20);
    expect(plan.vocabCount, 10);
    expect(plan.readingWords, 0);
    expect(plan.readingDone, isTrue);
    expect(plan.allTracksDone, isFalse);
    expect(plan.nextTrack, TodayStudyTrack.video);

    await store.saveProgress(
      videoDoneMs: 20 * 60 * 1000,
      vocabDone: 4,
      lastTrack: TodayStudyTrack.vocab,
    );
    plan = store.studyPlan;
    expect(plan.videoDone, isTrue);
    expect(plan.vocabTrackDone, isFalse);
    expect(plan.nextTrack, TodayStudyTrack.vocab);
    expect(plan.lastTrack, TodayStudyTrack.vocab);

    await store.saveProgress(vocabDone: 10);
    plan = store.studyPlan;
    expect(plan.allTracksDone, isTrue);
    expect(plan.nextTrack, isNull);

    final TodayJourneyStore tomorrow = TodayJourneyStore(
      'learner',
      DateTime(2026, 11, 27),
    );
    await store.copyQuotasTo(tomorrow, reason: '接着昨天继续学');
    final TodayStudyPlan carried = tomorrow.studyPlan;
    expect(carried.quotasConfigured, isTrue);
    expect(carried.videoMinutes, 20);
    expect(carried.vocabCount, 10);
    expect(carried.readingWords, 0);
  });

  test('video materials support multi append with duration', () async {
    final Directory directory = await Directory.systemTemp.createTemp(
      'today_journey_multi_video',
    );
    addTearDown(() async {
      await Hive.close();
      await directory.delete(recursive: true);
    });
    Hive.init(directory.path);
    await Hive.openBox<String>('prefs');

    final TodayJourneyStore store = TodayJourneyStore(
      'learner',
      DateTime(2026, 11, 27),
    );
    await store.addSelectedMaterial(
      TodayStudyTrack.video,
      (route: '/library?courseId=a', title: 'A', durationMinutes: 20),
    );
    await store.addSelectedMaterial(
      TodayStudyTrack.video,
      (route: '/library?courseId=b', title: 'B', durationMinutes: 15),
    );
    final bool third = await store.addSelectedMaterial(
      TodayStudyTrack.video,
      (route: '/library?courseId=a', title: 'A again', durationMinutes: 20),
    );
    expect(third, isFalse);
    expect(store.selectedMaterials(TodayStudyTrack.video).length, 2);
    expect(
      store.selectedMaterials(TodayStudyTrack.video).fold<int>(
        0,
        (int sum, JourneyActivity e) => sum + e.durationMinutes,
      ),
      35,
    );
  });

  test('nextTrack prefers lastTrack among unfinished quotas', () {
    const TodayStudyPlan plan = TodayStudyPlan(
      videoMinutes: 15,
      vocabCount: 20,
      readingWords: 300,
      videoDoneMs: 0,
      vocabDone: 0,
      readingWordsDone: 0,
      lastTrack: TodayStudyTrack.reading,
      quotasConfigured: true,
    );
    expect(plan.unfinishedOrdered(), <TodayStudyTrack>[
      TodayStudyTrack.reading,
      TodayStudyTrack.video,
      TodayStudyTrack.vocab,
    ]);
  });
}
