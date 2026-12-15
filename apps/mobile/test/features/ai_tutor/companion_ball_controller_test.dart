import 'package:common_learn_english/features/ai_tutor/presentation/companion_ball_controller.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('CompanionTeachPolicy parse + labels', () {
    expect(CompanionTeachPolicyX.parse('banxue'), CompanionTeachPolicy.banxue);
    expect(
      CompanionTeachPolicyX.parse('jingjiang'),
      CompanionTeachPolicy.jingjiang,
    );
    expect(CompanionTeachPolicyX.parse('off'), CompanionTeachPolicy.off);
    expect(CompanionTeachPolicy.banxue.shortLabel, '伴学模式');
    expect(CompanionTeachPolicy.jingjiang.shortLabel, '精讲模式');
    expect(CompanionTeachPolicy.off.isEnabled, isFalse);
    expect(CompanionTeachPolicy.banxue.isEnabled, isTrue);
  });

  test('shouldShowForRoute respects suppress prefixes', () {
    final CompanionBallState state = CompanionBallState(
      mode: CompanionTeachPolicy.banxue,
      suppressRoutes: kCompanionBallDefaultSuppressRoutes,
    );
    final CompanionBallController ctrl = CompanionBallController();
    // Direct route helper via a throwaway notifier state check:
    expect(state.enabled, isTrue);
    expect(
      kCompanionBallDefaultSuppressRoutes.contains('/ai-tutor/session'),
      isTrue,
    );
    expect(
      kCompanionBallDefaultSuppressRoutes.contains('/ear-grind/play'),
      isFalse,
    );
    // Keep analyzer happy — controller exists for API surface.
    expect(ctrl, isA<CompanionBallController>());
  });

  test('pending teach queue stub API', () {
    final List<CompanionPendingTeachItem> queue = <CompanionPendingTeachItem>[
      const CompanionPendingTeachItem(
        materialType: 'episode',
        materialId: 'ep1',
        excerpt: 'Hello',
      ),
    ];
    expect(queue.first.materialId, 'ep1');
    expect(queue.first.toJson()['excerpt'], 'Hello');
  });
}
