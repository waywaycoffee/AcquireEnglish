import 'package:common_learn_english/features/word_guard/presentation/fx/pet_motion.dart';
import 'package:common_learn_english/features/word_guard/presentation/fx/reward_events.dart';
import 'package:common_learn_english/features/word_guard/presentation/fx/settlement_stars.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('奖励事件总线', () {
    test('订阅后能收到事件，多事件按顺序到达', () async {
      final RewardBus bus = RewardBus();
      final List<RewardEvent> got = <RewardEvent>[];
      final subscription = bus.stream.listen(got.add);
      bus.emit(const RewardEvent(kind: RewardKind.candy, amount: 1));
      bus.emitAll(const <RewardEvent>[
        RewardEvent(kind: RewardKind.shard, amount: 1),
      ]);
      await Future<void>.delayed(Duration.zero);
      expect(got.length, 2);
      expect(got.first.kind, RewardKind.candy);
      expect(got.last.kind, RewardKind.shard);
      await subscription.cancel();
      bus.dispose();
    });
  });

  group('宠物动作控制器', () {
    test('攻击与受击累加 tick，拖起状态可切换', () {
      final PetMotionController c = PetMotionController();
      expect(c.attackTick, 0);
      c.attack();
      c.attack();
      expect(c.attackTick, 2);
      c.hit();
      expect(c.hitTick, 1);
      expect(c.lifted, isFalse);
      c.setLifted(true);
      expect(c.lifted, isTrue);
      c.dispose();
    });
  });

  group('结算三星', () {
    testWidgets('三星与零星都能渲染，且有对应图标数量', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: Center(child: SettlementStars(stars: 3))),
        ),
      );
      await tester.pump(const Duration(milliseconds: 1200));
      expect(find.byIcon(Icons.star_rounded), findsNWidgets(3));

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: Center(child: SettlementStars(stars: 0))),
        ),
      );
      await tester.pump(const Duration(milliseconds: 1200));
      expect(find.byIcon(Icons.star_rounded), findsNothing);
      expect(find.byIcon(Icons.star_outline_rounded), findsNWidgets(3));
    });
  });
}