import 'package:common_learn_english/features/word_guard/domain/forest_boss_challenge.dart';
import 'package:common_learn_english/features/word_guard/domain/wg_rotating_games.dart';
import 'package:common_learn_english/features/word_guard/domain/word_guard_models.dart';
import 'package:common_learn_english/features/word_guard/domain/word_guard_stages.dart';
import 'package:common_learn_english/features/word_guard/presentation/wg_stage_map_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('boss scaling and quiz rewards preserve a combat phase', () {
    expect(ForestBossChallenge.healthFactor(1, endless: false), 10);
    expect(ForestBossChallenge.healthFactor(30, endless: false), 13);
    expect(ForestBossChallenge.healthFactor(30, endless: true), 8);
    expect(ForestBossChallenge.quizFraction(0), .10);
    expect(ForestBossChallenge.quizFraction(2), closeTo(.22, .001));
    expect(ForestBossChallenge.quizFraction(3), closeTo(.28, .001));
  });

  test('通关后轮换六区首领且不收回地图权限', () {
    expect(recommendedStage(29).id, 30);
    final ids = <int>{
      for (int i = 0; i < 6; i++)
        recommendedStage(30, DateTime(2026, 12, 30 + i)).id,
    };
    expect(ids, {5, 10, 15, 20, 25, 30});
    expect(nextPlayableStageId(30), 30);
  });

  test('首领两轮只触发一次，手动加练不挤占六个考词', () {
    final ForestBossChallenge challenge = ForestBossChallenge();
    final List<WordGuardCard> deck = List<WordGuardCard>.generate(
      6,
      (int i) => WordGuardCard(lemma: 'word$i'),
    );
    List<WordGuardCard>? check(int hp, int index) =>
        challenge.beginRound(hp: hp, maxHp: 101, deck: deck, nextWord: index);
    final List<WordGuardCard> first = check(101, 5)!;
    expect(check(51, 6), isNull);
    expect(challenge.remainingHp(99, 101, 500), 50);
    final List<WordGuardCard> second = check(50, 7)!;
    expect(challenge.remainingHp(50, 101, 500), 0);
    expect(<WordGuardCard>{...first, ...second}, unorderedEquals(deck));
    expect(check(1, 8), isNull);
    expect(check(0, 8), isNull);
  });

  test('轮动跨月、闰日和跨年每天切换', () {
    for (final DateTime day in <DateTime>[
      DateTime(2024, 2, 29),
      DateTime(2026, 12, 31),
      DateTime(2026, 1, 31),
    ]) {
      expect(
        wgRotatingGameForDay(day),
        isNot(wgRotatingGameForDay(DateTime(day.year, day.month, day.day + 1))),
      );
    }
  });

  testWidgets('窄屏可从首领预告备战，通关后只显示重刷奖励', (WidgetTester tester) async {
    int plays = 0;
    Widget card(int id, bool replay) => MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 300,
          child: WgStageBriefing(
            stage: stageOf(id)!,
            replay: replay,
            onPlay: () => plays++,
          ),
        ),
      ),
    );
    await tester.pumpWidget(card(15, false));
    expect(find.textContaining('盾甲虫'), findsOneWidget);
    expect(find.textContaining('糖果 +8'), findsOneWidget);
    await tester.tap(find.textContaining('霜角牦'));
    expect(plays, 1);
    await tester.pumpWidget(card(30, true));
    expect(find.textContaining('首通'), findsNothing);
    expect(find.text('重刷 · 进化盒 +4'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
