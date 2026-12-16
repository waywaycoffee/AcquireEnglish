import 'package:common_learn_english/features/word_guard/presentation/game/forest_monkey.dart';
import 'package:common_learn_english/features/word_guard/domain/word_guard_collectibles.dart';
import 'package:common_learn_english/features/word_guard/presentation/word_guard_collectibles_provider.dart';
import 'package:common_learn_english/features/word_guard/presentation/game/wg_pet_actor.dart';
import 'package:common_learn_english/features/word_guard/domain/battle_motion.dart';
import 'package:common_learn_english/features/word_guard/domain/word_guard_models.dart';
import 'package:common_learn_english/features/word_guard/domain/word_guard_stages.dart';
import 'package:common_learn_english/features/word_guard/presentation/wg_rush_battle_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'forest_learning_test.dart' show scope;

void main() {
  test(
    'entry, motion and exit coordinates stay aligned for all lane heights',
    () {
      for (final double height in <double>[260, 480, 900]) {
        for (final bool boss in <bool>[false, true]) {
          final double start = laneY(-.08, height, boss: boss);
          expect(start, greaterThan(0));
          expect(laneY(0, height, boss: boss), greaterThan(start));
          expect(laneY(1, height, boss: boss), closeTo(1, 1e-9));
        }
      }
    },
  );
  test('simulation preserves time on different refresh rates', () {
    for (final int hz in <int>[60, 90, 120, 144]) {
      final BattleClock clock = BattleClock();
      double elapsed = 0;
      for (int i = 0; i < hz * 10; i++) {
        elapsed += clock.advance(1 / hz);
        expect(clock.remainder, inInclusiveRange(0, BattleClock.step));
      }
      expect(elapsed, closeTo(10, 1e-8));
      expect(clock.advance(10), lessThanOrEqualTo(2 * BattleClock.step));
    }
  });
  test('impact settles after a short overshoot', () {
    expect(battleRecoil(0), 0);
    expect(battleRecoil(.05), greaterThan(.4));
    expect(battleRecoil(.16), lessThan(0));
    expect(battleRecoil(.22), 0);
  });
  testWidgets(
    'battle paints cached mobs across high refresh ticks and teardown',
    (WidgetTester tester) async {
      final ProviderContainer container = scope();
      addTearDown(container.dispose);
      final inventory = container.read(wordGuardCollectiblesProvider.notifier);
      await inventory.markStageCleared(stageId: 'test', candy: 0, shards: 15);
      await inventory.unlockPetWithShards(WordGuardPetId.catSnow);
      const MethodChannel tts = MethodChannel('flutter_tts');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        tts,
        (MethodCall call) async => 1,
      );
      tester.view.physicalSize = const Size(390, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: WgRushBattleScreen(
              prepareAssets: (BuildContext context, Set<String> art) async {},
              stage: kWordGuardStages.first,
              support: WordGuardPetId.hamster,
              forcedDeck: <WordGuardCard>[
                for (int i = 0; i < 8; i++)
                  WordGuardCard(lemma: 'english$i', gloss: '英语'),
              ],
            ),
          ),
        ),
      );
      for (int i = 0; i < 200; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      expect(find.textContaining('english'), findsWidgets);
      final actors = tester.widgetList<WgPetActor>(find.byType(WgPetActor));
      expect(
        actors.map((a) => a.petId),
        containsAll([WordGuardPetId.catSnow, WordGuardPetId.hamster]),
      );
      expect(actors.every((a) => !a.showDisc), isTrue);
      expect(
        actors.firstWhere((a) => a.petId == WordGuardPetId.hamster).actionSeq,
        greaterThan(1),
      );
      for (int i = 0; i < 40; i++) {
        await tester.pump(const Duration(microseconds: 8333));
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 3));
    },
  );
  testWidgets('endless formation summons two temporary monkey echoes', (
    tester,
  ) async {
    final container = scope();
    addTearDown(container.dispose);
    final inventory = container.read(wordGuardCollectiblesProvider.notifier);
    for (final stage in kWordGuardStages) {
      await inventory.markStageCleared(stageId: stage.key, candy: 0, shards: 0);
    }
    tester.view.physicalSize = const Size(390, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: WgRushBattleScreen(
            stage: kWordGuardStages.last,
            endless: true,
            prepareAssets: (_, __) async {},
            forcedDeck: [
              for (int i = 0; i < 8; i++)
                WordGuardCard(lemma: 'word$i', gloss: '词'),
            ],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byType(ForestMonkey), findsOneWidget);
    expect(find.textContaining('无尽 · 第 1 波'), findsOneWidget);
    for (
      int i = 0;
      i < 140 && find.byType(ForestMonkey).evaluate().length < 3;
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byType(ForestMonkey), findsNWidgets(3));
    for (int i = 0; i < 32; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byType(ForestMonkey), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 3));
  });
  testWidgets('final wave spawns a boss and opens its first word challenge', (
    WidgetTester tester,
  ) async {
    final ProviderContainer container = scope();
    addTearDown(container.dispose);
    const MethodChannel tts = MethodChannel('flutter_tts');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      tts,
      (MethodCall call) async => 1,
    );
    tester.view.physicalSize = const Size(390, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: WgRushBattleScreen(
            prepareAssets: (BuildContext context, Set<String> art) async {},
            stage: const WordGuardStage(
              id: 1,
              zoneId: 1,
              indexInZone: 1,
              waveCount: 1,
              enemyPool: <String>['slime'],
              firstClearCandy: 6,
              firstClearBoxes: 2,
              bossName: '森林精英',
            ),
            forcedDeck: <WordGuardCard>[
              for (int i = 0; i < 8; i++)
                WordGuardCard(lemma: 'english$i', gloss: '英语'),
            ],
          ),
        ),
      ),
    );
    for (int i = 0; i < 320; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      if (find.textContaining('森林精英 · 第 1 轮').evaluate().isNotEmpty) break;
    }
    expect(find.textContaining('森林精英 · 第 1 轮'), findsOneWidget);
    expect(find.textContaining(RegExp(r'森林精英 · [0-9]+%')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 3));
  });
}
