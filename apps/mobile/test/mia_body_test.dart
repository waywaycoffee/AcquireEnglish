import 'package:common_learn_english/features/digital_human/domain/coach_animation_timeline.dart';
import 'package:common_learn_english/features/digital_human/domain/mia_body.dart';
import 'package:common_learn_english/features/digital_human/domain/mia_body_cues.dart';
import 'package:common_learn_english/features/digital_human/domain/semantic_motion.dart';
import 'package:common_learn_english/features/digital_human/domain/face_grid_expression.dart';
import 'package:common_learn_english/features/digital_human/domain/mia_gestures.dart';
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

  MiaBodyFrame poseAt({
    required int fps,
    required int frame,
    required StageAction action,
  }) {
    final MiaBodyRig rig = MiaBodyRig();
    late MiaBodyFrame framePose;
    for (int i = 0; i <= frame; i++) {
      framePose = tick(rig, i / fps, action);
    }
    return framePose;
  }

  test('reader gain limits head travel without changing bone lengths', () {
    final MiaGestures full = MiaGestures();
    final MiaGestures compact = MiaGestures();
    final MiaBodyRig rig = MiaBodyRig();
    for (int i = 0; i < 90; i++) {
      final double t = i / 60;
      final FaceExpression intent = i < 42
          ? FaceExpression.expect
          : FaceExpression.demo;
      final MiaGesture a = full.sample(t, intent);
      final MiaGesture b = compact.sample(t, intent, motionScale: .4);
      expect(b.tilt, closeTo(.4 * a.tilt, 1e-8));
      expect(b.turn, closeTo(.4 * a.turn, 1e-8));
      expect(b.lean, closeTo(.4 * a.lean, 1e-8));
      expect(b.nod, closeTo(.4 * a.nod, 1e-8));
      final MiaBodyFrame body = rig.sample(t, (
        action: StageAction.welcome,
        weight: i / 90,
        phase: i / 90,
        serial: 1,
        side: 1,
      ), motionScale: .4);
      for (final MiaArm arm in <MiaArm>[body.left, body.right]) {
        final double dz = arm.depth - arm.upperDepth;
        expect(
          (arm.elbow - arm.shoulder).distanceSquared +
              arm.upperDepth * arm.upperDepth,
          closeTo(535 * 535, .001),
        );
        expect(
          (arm.wrist - arm.elbow).distanceSquared + dz * dz,
          closeTo(465 * 465, .001),
        );
      }
    }
  });

  test('the active clavicle leads the hand and cloth follows the joint', () {
    final MiaBodyRig rig = MiaBodyRig();
    final MiaArm rest = tick(rig, 0, StageAction.welcome).right;
    late MiaBodyFrame early;
    late MiaBodyFrame peak;
    late MiaBodyFrame release;
    for (int i = 1; i <= 102; i++) {
      final MiaBodyFrame pose = tick(rig, i / 60, StageAction.welcome);
      if (i == 13) early = pose;
      if (i == 46) peak = pose;
      if (i == 102) release = pose;
    }
    expect(peak.left.shoulder.dy - peak.right.shoulder.dy, greaterThan(32));
    final double shoulder =
        (rest.shoulder.dy - early.right.shoulder.dy) /
        (rest.shoulder.dy - peak.right.shoulder.dy);
    final double wrist =
        (rest.wrist.dy - early.right.wrist.dy) /
        (rest.wrist.dy - peak.right.wrist.dy);
    expect(shoulder, greaterThan(wrist));
    expect(early.right.drape, lessThan(shoulder));
    expect(peak.right.drape, greaterThan(.88));
    expect(release.right.drape, greaterThan(early.right.drape));
    for (int i = 103; i <= 157; i++) {
      tick(rig, i / 60, StageAction.welcome);
    }
    expect(
      tick(rig, 158 / 60, StageAction.welcome).right.drape,
      lessThan(.035),
    );
  });

  test('symmetric gestures keep the sternum centered and shoulders level', () {
    for (final StageAction action in <StageAction>[
      StageAction.read,
      StageAction.drive,
      StageAction.open,
    ]) {
      final MiaBodyRig rig = MiaBodyRig();
      for (int i = 0; i <= 140; i++) {
        final MiaBodyFrame pose = tick(rig, i / 60, action);
        expect(pose.shift.abs(), lessThan(9), reason: action.name);
        expect(
          (pose.left.shoulder.dy - pose.right.shoulder.dy).abs(),
          lessThan(9),
          reason: action.name,
        );
      }
    }
  });

  test('each 3D arm segment stays the same length through every gesture', () {
    for (final StageAction action in StageAction.values) {
      final MiaBodyRig rig = MiaBodyRig();
      for (int i = 0; i <= 100; i++) {
        final MiaBodyFrame pose = tick(rig, i / 48, action);
        for (final MiaArm arm in <MiaArm>[pose.left, pose.right]) {
          final double dz = arm.depth - arm.upperDepth;
          final double upper =
              (arm.shoulder - arm.elbow).distanceSquared +
              arm.upperDepth * arm.upperDepth;
          final double lower =
              (arm.elbow - arm.wrist).distanceSquared + dz * dz;
          if ((upper - 535 * 535).abs() > .01 ||
              (lower - 465 * 465).abs() > .01 ||
              !arm.palm.isFinite ||
              !arm.drape.isFinite ||
              arm.drape < 0 ||
              arm.drape > 1) {
            fail('Invalid joint projection for ${action.name} at frame $i');
          }
        }
      }
    }
  });

  test(
    '30, 60 and 120 Hz converge, and a ticker restart clears stored strain',
    () {
      final MiaBodyFrame slow = poseAt(
        fps: 30,
        frame: 21,
        action: StageAction.welcome,
      );
      for (final int fps in <int>[60, 120]) {
        final MiaBodyFrame pose = poseAt(
          fps: fps,
          frame: fps * 7 ~/ 10,
          action: StageAction.welcome,
        );
        expect(
          (pose.right.shoulder - slow.right.shoulder).distance,
          lessThan(2),
        );
        expect((pose.right.elbow - slow.right.elbow).distance, lessThan(3));
        expect((pose.right.wrist - slow.right.wrist).distance, lessThan(7));
        expect(pose.right.drape, closeTo(slow.right.drape, .04));
      }
      final MiaBodyRig rig = MiaBodyRig();
      for (int i = 0; i <= 50; i++) {
        tick(rig, i / 60, StageAction.welcome);
      }
      final MiaBodyFrame reset = tick(rig, 0, StageAction.read);
      final MiaBodyFrame initial = tick(MiaBodyRig(), 0, StageAction.read);
      expect(reset.right.shoulder, initial.right.shoulder);
      expect(reset.right.wrist, initial.right.wrist);
      expect(reset.right.drape, initial.right.drape);
    },
  );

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
