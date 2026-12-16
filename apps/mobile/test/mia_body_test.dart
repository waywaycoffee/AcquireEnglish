import 'package:common_learn_english/features/digital_human/domain/coach_animation_timeline.dart';
import 'package:common_learn_english/features/digital_human/domain/mia_body.dart';
import 'package:common_learn_english/features/digital_human/domain/mia_body_cues.dart';
import 'package:common_learn_english/features/digital_human/domain/semantic_motion.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  MiaBodyFrame tick(
    MiaBodyRig rig,
    double time,
    StageAction action, {
    bool listening = false,
  }) {
    final MiaBodyBeat beat = rig.cues.sample(
      time,
      turn: listening ? 2 : 1,
      motion: listening ? CoachMotion.listening : CoachMotion.speaking,
      active: !listening,
      voiced: !listening,
      question: false,
      praise: false,
      semantic: action,
    );
    return rig.sample(time, beat);
  }

  test(
    'every action moves a wrist, stays reachable and settles at the waist',
    () {
      for (final StageAction action in StageAction.values) {
        final MiaBodyRig rig = MiaBodyRig();
        final MiaBodyFrame start = tick(rig, 0, action);
        MiaBodyFrame current = start;
        double excursion = 0;
        for (int i = 1; i <= 150; i++) {
          current = tick(rig, i / 60, action);
          for (final MiaArm arm in <MiaArm>[current.left, current.right]) {
            final MiaArm rest = arm == current.left ? start.left : start.right;
            final double moved = (arm.wrist - rest.wrist).distance;
            if (moved > excursion) excursion = moved;
            if ((arm.elbow - arm.wrist).distance > 465 ||
                arm.wrist.dx.abs() > 555 ||
                !arm.depth.isFinite ||
                arm.wrist.dy > 1250 ||
                arm.wrist.dy < 460) {
              fail('${action.name} unreachable at frame $i');
            }
          }
        }
        expect(excursion, greaterThan(105), reason: action.name);
        expect(
          (current.right.wrist - start.right.wrist).distance,
          lessThan(22),
          reason: action.name,
        );
        expect(
          (current.left.wrist - start.left.wrist).distance,
          lessThan(22),
          reason: action.name,
        );
      }
    },
  );

  test('a listening interruption goes directly from wave to cupped hand', () {
    final MiaBodyRig rig = MiaBodyRig();
    MiaBodyFrame pose = tick(rig, 0, StageAction.welcome);
    for (int i = 1; i <= 44; i++) {
      pose = tick(rig, i / 60, StageAction.welcome);
    }
    final double before = pose.right.wrist.dy;
    expect(before, lessThan(750));
    for (int i = 45; i <= 85; i++) {
      final MiaBodyFrame next = tick(
        rig,
        i / 60,
        StageAction.listen,
        listening: true,
      );
      expect((pose.right.wrist - next.right.wrist).distance, lessThan(22));
      expect(next.right.wrist.dy, lessThan(835));
      pose = next;
    }
  });

  test('pointing, praise and driver practice change the finger pose', () {
    MiaArm peak(StageAction action) {
      final MiaBodyRig rig = MiaBodyRig();
      for (int i = 0; i < 40; i++) {
        tick(rig, i / 60, action);
      }
      return tick(rig, 40 / 60, action).right;
    }

    final MiaArm point = peak(StageAction.point);
    expect(point.index, lessThan(.08));
    expect(point.curl, greaterThan(.8));
    final MiaArm thumb = peak(StageAction.cheer);
    expect(thumb.thumb, lessThan(.05));
    expect(thumb.index, greaterThan(.9));
    expect(motionCues('driver').single.action, StageAction.drive);
    expect(peak(StageAction.drive).curl, greaterThan(.8));
  });
}
