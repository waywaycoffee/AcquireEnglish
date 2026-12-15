import 'dart:math';
import 'package:common_learn_english/features/word_guard/presentation/wg_pachinko_screen.dart';
import 'package:common_learn_english/features/word_guard/presentation/wg_loadout_screen.dart';
import 'package:common_learn_english/features/word_guard/domain/word_guard_stages.dart';
import 'package:common_learn_english/features/daily_review/domain/daily_review.dart';
import 'package:common_learn_english/features/daily_review/presentation/daily_review_provider.dart';
import 'package:common_learn_english/features/authentication/presentation/account_storage.dart';
import 'package:common_learn_english/features/home/presentation/learning_dashboard_provider.dart';
import 'package:common_learn_english/features/word_guard/domain/forest_learning.dart';
import 'package:common_learn_english/features/word_guard/domain/word_guard_models.dart';
import 'package:common_learn_english/features/word_guard/domain/word_guard_collectibles.dart';
import 'package:common_learn_english/features/word_guard/presentation/forest_journal.dart';
import 'package:common_learn_english/features/word_guard/presentation/wg_skills.dart';
import 'package:common_learn_english/features/word_guard/presentation/boss_quiz_sheet.dart';
import 'package:common_learn_english/features/word_guard/presentation/pet_shell_buddy.dart';
import 'package:common_learn_english/features/word_guard/presentation/word_guard_collectibles_provider.dart';
import 'package:common_learn_english/features/word_guard/presentation/game/wg_pet_rig.dart';
import 'package:common_learn_english/features/word_guard/presentation/wg_pet_room_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Today extends LearningActivityNotifier {
  @override
  LearningActivityState build() {
    final day = const LearningActivityState(records: {}).today;
    return LearningActivityState(
      records: {day.dayKey: day.copyWith(shadowingCount: 3, savedWordCount: 4)},
    );
  }
}

class _Review extends DailyReviewNotifier {
  @override
  DailyReviewState build() => const DailyReviewState();
}

ProviderContainer scope() => ProviderContainer(
  overrides: [
    studyAccountProvider.overrideWithValue('test'),
    dailyReviewProvider.overrideWith(_Review.new),
    reviewSourcesProvider.overrideWithValue([]),
    learningActivityProvider.overrideWith(_Today.new),
  ],
);

void main() {
  WordGuardCard card(String name) => WordGuardCard(lemma: name, gloss: '词');
  test('3+2+1 distinct sources, refill and sample beyond index 240', () {
    final pool = forestDeck(
      due: ['a', 'b', 'c', 'd'].map(card),
      missed: ['A', 'e', 'f'].map(card),
      recent: [card('g')],
      book: List.generate(900, (i) => card('w$i')),
      rng: Random(8),
    );
    expect(pool.take(6).map((c) => c.lemma), ['a', 'b', 'c', 'e', 'f', 'g']);
    expect(pool.length, 240);
    expect(pool.any((e) => e.lemma.startsWith('w8')), isTrue);
    expect(
      forestDeck(
        due: [],
        missed: [],
        recent: [],
        book: [],
        rng: Random(),
      ).length,
      6,
    );
    expect(forestMisses([card('Crow'), card('crow')]).length, 1);
    expect(
      assembleTodayBattle(
        due: [card('due')],
        toLearn: [card('new'), card('also-new')],
        collectedToday: [card('saved'), card('new')],
      ).map((c) => c.lemma),
      ['new', 'also-new', 'saved', 'due'],
    );
    expect(
      assembleTodayBattle(
        due: [card('only-due')],
        toLearn: const [],
        collectedToday: const [],
      ).single.lemma,
      'only-due',
    );
  });
  test('all five rigs and fourteen moments produce finite poses', () {
    expect(ForestMoment.values.map((e) => e.action).toSet().length, 14);
    for (final pet in WordGuardPetId.values) {
      for (final m in ForestMoment.values) {
        for (int i = 0; i <= 20; i++) {
          final pose = solvePetPose(
            action: m.action,
            seconds: i / 10,
            phase: i / 20,
            blink: 1,
            rig: petRigFor(pet),
          );
          expect(pose.bodyRot.isFinite && pose.bodySy > 0, true);
        }
      }
    }
  });
  test('skill pairs require both skills and trigger on exactly one cast', () {
    for (final c in ForestCombo.values) {
      expect(c.paired([c.a]), false);
      expect(c.paired([c.b, c.a]), true);
      expect(WgSkillId.values.where(c.triggers).length, 1);
      expect(c.triggers(c.a) || c.triggers(c.b), true);
    }
  });
  test('daily handshake is idempotent and persists in save data', () async {
    final c = scope();
    addTearDown(c.dispose);
    final n = c.read(wordGuardCollectiblesProvider.notifier);
    final before = c.read(wordGuardCollectiblesProvider).candy;
    await Future.wait([n.claimJournal(), n.claimJournal()]);
    final state = WordGuardCollectiblesState.fromJson(
      c.read(wordGuardCollectiblesProvider).toJson().cast<String, dynamic>(),
    );
    expect(state.candy, before + 3);
    expect(state.friendship['hamster'], 1);
    expect(state.journalDay, c.read(learningActivityProvider).today.dayKey);
  });
  test('streak, retry and recovery have separate moments', () {
    final bus = PetMomentBus.instance..reset();
    final q = PetShellSummon.instance..clear();
    for (int i = 0; i < 3; i++) {
      bus.noteAnswer(correct: true);
    }
    expect(q.take()?.$2, WgPetAction.win);
    bus.noteAnswer(correct: false);
    expect(q.take(), isNull);
    bus.noteAnswer(correct: false);
    expect(q.take()?.$2, WgPetAction.cheer);
    bus.noteAnswer(correct: true);
    expect(q.take()?.$2, WgPetAction.highFive);
    bus.reset();
  });
  testWidgets('dismissing a quiz preserves only submitted answers', (
    tester,
  ) async {
    const q = BossQuizQuestion(
      lemma: 'rain',
      gloss: '雨',
      options: ['rain', 'wind'],
      correct: 'rain',
      listen: false,
    );
    late Future<BossQuizOutcome> result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => TextButton(
              onPressed: () {
                result = showBossQuizSegment(
                  ctx,
                  questions: [q, q],
                  onPlay: (_) async {},
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    for (final answered in [false, true]) {
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      if (answered) {
        await tester.tap(find.text('wind'));
        await tester.pump(const Duration(milliseconds: 700));
      }
      await tester.tapAt(const Offset(4, 4));
      await tester.pumpAndSettle();
      final r = await result;
      expect(r.asked, answered ? 1 : 0);
      expect(r.leaks, answered ? <String>['rain'] : <String>[]);
    }
  });
  test('each marble weight matches its displayed probability', () {
    final counts = List<int>.filled(6, 0);
    for (int i = 0; i < 100; i++) {
      counts[marbleSlotFor(i)]++;
    }
    expect(counts, [40, 30, 14, 8, 6, 2]);
  });
  test('one marble cannot be redeemed twice and daily cap applies', () async {
    final c = scope();
    addTearDown(c.dispose);
    final n = c.read(wordGuardCollectiblesProvider.notifier);
    await n.grantRewards(marbles: 1, candy: 40);
    final r = await n.grantRewards(useMarble: true, candy: 8);
    expect(r.candyDelta, 0);
    expect(r.shardDelta, 1);
    expect(c.read(wordGuardCollectiblesProvider).marbles, 0);
    await expectLater(
      n.grantRewards(useMarble: true, shards: 10),
      throwsStateError,
    );
  });
  testWidgets('compact loadout offers six fallback words and main talent', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 680);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final c = scope();
    addTearDown(c.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          home: WgLoadoutScreen(stage: kWordGuardStages.first),
        ),
      ),
    );
    await tester.pump();
    expect(find.textContaining('首次选错'), findsOneWidget);
    expect(find.text('forest'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('shell leaves outside taps available and hides during battle', (
    tester,
  ) async {
    final c = scope();
    addTearDown(c.dispose);
    int taps = 0;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          home: Stack(
            fit: StackFit.expand,
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  taps++;
                },
              ),
              const PetShellBuddy(),
            ],
          ),
        ),
      ),
    );
    PetShellSummon.instance.summon('测试击掌');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('测试击掌'), findsOneWidget);
    await tester.tapAt(const Offset(100, 100));
    expect(taps, 1);
    pushShellPetQuiet();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('测试击掌'), findsNothing);
    popShellPetQuiet();
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets(
    'pet room shows actions and a daily handshake on compact screen',
    (tester) async {
      tester.view.physicalSize = const Size(375, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final c = scope();
      addTearDown(c.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: const MaterialApp(home: WgPetRoomScreen()),
        ),
      );
      await tester.pump();
      expect(find.text('接住词卡'), findsOneWidget);
      await tester.tap(find.text('接住词卡'));
      await tester.pump(const Duration(milliseconds: 230));
      await tester.tap(find.textContaining('击掌领取'));
      await tester.pump();
      expect(find.text('已领取'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
