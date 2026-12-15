import 'dart:ui' as ui;

import 'package:common_learn_english/features/authentication/presentation/account_storage.dart';
import 'package:common_learn_english/features/home/presentation/learning_dashboard_provider.dart';
import 'package:common_learn_english/features/word_guard/domain/word_guard_collectibles.dart';
import 'package:common_learn_english/features/word_guard/presentation/fx/reward_events.dart';
import 'package:common_learn_english/features/word_guard/presentation/fx/reward_toast_host.dart';
import 'package:common_learn_english/features/word_guard/presentation/fx/skill_motion.dart';
import 'package:common_learn_english/features/word_guard/presentation/game/wg_pet_rig.dart';
import 'package:common_learn_english/features/word_guard/presentation/pet_shell_buddy.dart';
import 'package:common_learn_english/features/word_guard/presentation/wg_skills.dart';
import 'package:common_learn_english/features/word_guard/presentation/word_guard_collectibles_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'forest_learning_test.dart' show scope;

void main() {
  test(
    'all module motions and all eight skill painters can run start to end',
    () {
      for (final WordGuardPetId id in WordGuardPetId.values) {
        for (final (_, WgPetAction action) in modulePetMoments.values) {
          for (int i = 0; i <= 20; i++) {
            final WgPetPose pose = solvePetPose(
              action: action,
              seconds: i / 10,
              phase: i / 20,
              blink: 1,
              rig: petRigFor(id),
            );
            expect(pose.bodyDy.isFinite && pose.bodySy > 0, isTrue);
          }
        }
      }
      final ui.PictureRecorder recorder = ui.PictureRecorder();
      final Canvas canvas = Canvas(recorder);
      for (final WgSkillId id in WgSkillId.values) {
        for (int i = 0; i <= 20; i++) {
          paintSkillMotion(
            canvas,
            id,
            const Offset(80, 80),
            60,
            i / 20,
            Colors.blue,
          );
          expect(canvas.getSaveCount(), 1);
        }
      }
      recorder.endRecording().dispose();
    },
  );

  test('daily milestones only fire when crossed', () {
    final LearningDailyRecord a = LearningDailyRecord.empty('2026-12-15');
    final LearningDailyRecord b = a.copyWith(
      readingStudyMilliseconds: 120000,
      shadowingCount: 3,
      savedWordCount: 3,
      checkedIn: true,
      oralTurns: 1,
    );
    expect(completedTaskEvents(a, b).map((RewardEvent e) => e.label), <String>[
      '阅读',
      '跟读',
      '收藏',
      '打卡',
      '首次开口',
    ]);
    expect(completedTaskEvents(b, b), isEmpty);
    expect(
      completedTaskEvents(LearningDailyRecord.empty('yesterday'), b),
      isEmpty,
    );
  });

  test(
    'cap, pachinko fallback, journal and best stars report actual gains',
    () async {
      final ProviderContainer c = scope();
      addTearDown(c.dispose);
      final List<RewardEvent> got = <RewardEvent>[];
      final sub = c.read(rewardBusProvider).stream.listen(got.add);
      addTearDown(sub.cancel);
      final WordGuardCollectiblesNotifier bag = c.read(
        wordGuardCollectiblesProvider.notifier,
      );
      await bag.grantRewards(candy: 100, boxes: 2, marbles: 1, shards: 3);
      await Future<void>.delayed(Duration.zero);
      expect(got.map((RewardEvent e) => e.kind), <RewardKind>[
        RewardKind.candy,
        RewardKind.shard,
        RewardKind.box,
        RewardKind.ball,
      ]);
      expect(got.first.amount, WordGuardCollectiblesState.dailyCandyCap);
      got.clear();
      await bag.grantRewards(candy: 5, useMarble: true);
      await bag.claimJournal();
      await bag.claimJournal();
      await Future<void>.delayed(Duration.zero);
      expect(got.map((RewardEvent e) => e.kind), <RewardKind>[
        RewardKind.shard,
        RewardKind.friendship,
      ]);
      got.clear();
      for (final int stars in <int>[2, 1, 3]) {
        await bag.markStageCleared(
          stageId: 'stage_1',
          candy: 6,
          shards: 1,
          boxes: 2,
          stars: stars,
        );
      }
      await Future<void>.delayed(Duration.zero);
      expect(
        got
            .where((RewardEvent e) => e.kind == RewardKind.star)
            .map((RewardEvent e) => e.amount),
        <int>[2, 1],
      );
      expect(
        got.where((RewardEvent e) => e.kind == RewardKind.candy).length,
        1,
      );
      expect(got.where((RewardEvent e) => e.kind == RewardKind.box).length, 3);
    },
  );

  testWidgets(
    'narrow screen settlement groups items, passes taps and clears on account switch',
    (WidgetTester tester) async {
      final ProviderContainer c = ProviderContainer(
        overrides: [studyAccountProvider.overrideWithValue('test')],
      );
      addTearDown(c.dispose);
      int taps = 0;
      tester.view.physicalSize = const Size(300, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(
                disableAnimations: true,
                size: Size(300, 640),
              ),
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => taps++,
                  ),
                  const RewardToastHost(),
                ],
              ),
            ),
          ),
        ),
      );
      final RewardBus bus = c.read(rewardBusProvider);
      bus.completeTask('语法闯关');
      await c
          .read(wordGuardCollectiblesProvider.notifier)
          .grantRewards(candy: 2, boxes: 1, marbles: 3, shards: 2);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('语法闯关完成'), findsOneWidget);
      expect(find.text('糖果 +2'), findsOneWidget);
      expect(find.text('进化盒 +1'), findsOneWidget);
      expect(find.text('弹珠 +3'), findsOneWidget);
      await tester.tapAt(const Offset(100, 40));
      expect(taps, 1);
      c.updateOverrides([studyAccountProvider.overrideWithValue('other')]);
      await tester.pump();
      expect(find.text('糖果 +2'), findsNothing);
      c.read(rewardToastEnabledProvider.notifier).set(false);
      bus.completeTask('测试');
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('测试完成'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
