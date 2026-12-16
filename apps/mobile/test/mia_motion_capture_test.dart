import 'dart:math' as math;

import 'package:common_learn_english/features/digital_human/domain/mia_body.dart';
import 'package:common_learn_english/features/digital_human/domain/mia_motion_capture.dart';
import 'package:common_learn_english/features/digital_human/domain/semantic_motion.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a held or interrupted stroke cannot drift or jump at a key', () {
    for (final MiaStroke stroke in MiaStroke.values) {
      expect(stroke.sample(-1), stroke.sample(0));
      expect(stroke.sample(2), stroke.sample(1));
      MiaStrokePose prior = stroke.sample(0);
      for (int i = 1; i <= 1000; i++) {
        final MiaStrokePose pose = stroke.sample(i / 1000);
        final double distance = math.sqrt(
          math.pow(pose.x - prior.x, 2) + math.pow(pose.y - prior.y, 2),
        );
        if (distance > 3 ||
            (pose.angle - prior.angle).abs() > .025 ||
            (pose.out - prior.out).abs() > 1 ||
            (pose.reach - prior.reach).abs() > 1) {
          fail('Discontinuity in ${stroke.name} at sample $i');
        }
        prior = pose;
      }
    }
  });

  test('wave reversals have distinct spans and stay inside the portrait', () {
    final List<double> peaks = <double>[];
    double last = MiaStroke.wave.sample(0).x;
    double delta = 0;
    for (int i = 1; i <= 240; i++) {
      final double x = MiaStroke.wave.sample(i / 240).x;
      if (delta > 0 && x < last) peaks.add(last);
      delta = x - last;
      last = x;
      expect(x, inInclusiveRange(420, 505));
    }
    expect(peaks.length, greaterThanOrEqualTo(2));
    expect((peaks[0] - peaks[1]).abs(), greaterThan(10));
  });

  test('steering preserves grip distance and actually reverses both hands', () {
    double high = 0;
    double low = 0;
    for (int i = 0; i <= 120; i++) {
      final MiaStrokePose a = MiaStroke.steer.sample(i / 120);
      final MiaStrokePose b = MiaStroke.follow.sample(i / 120);
      final double x = a.x + b.x;
      final double y = a.y - b.y;
      expect(math.sqrt(x * x + y * y), closeTo(576, 3));
      expect(a.angle + b.angle, closeTo(-.56, .003));
      high = math.max(high, y);
      low = math.min(low, y);
    }
    expect(high, greaterThan(75));
    expect(low, lessThan(-85));
  });

  test('the speaking rig follows the cue even when the lead hand swaps', () {
    for (final double side in <double>[-1, 1]) {
      final MiaBodyRig rig = MiaBodyRig();
      final MiaBodyFrame pose = rig.sample(0, (
        action: StageAction.explain,
        serial: 1,
        phase: .48,
        weight: 1,
        side: side,
      ));
      final MiaArm lead = side == 1 ? pose.right : pose.left;
      final MiaArm other = side == 1 ? pose.left : pose.right;
      final MiaStrokePose stroke = MiaStroke.explain.sample(.48);
      expect(lead.wrist.dx - .64 * pose.shift, closeTo(side * stroke.x, .001));
      expect(lead.angle, closeTo(side * stroke.angle, .001));
      expect(lead.wrist.dy, lessThan(other.wrist.dy - 200));
    }
  });

  test('the question gesture presents both palms upwards', () {
    final MiaBodyRig rig = MiaBodyRig();
    for (int i = 0; i <= 60; i++) {
      final MiaBodyFrame frame = rig.sample(i / 60, (
        action: StageAction.open,
        serial: 1,
        phase: .25 + i / 150,
        weight: 1,
        side: 1,
      ));
      for (final MiaArm arm in <MiaArm>[frame.left, frame.right]) {
        // Project the palm's local normal onto the studio vertical.
        final double up =
            -math.cos(arm.angle) * math.sin(arm.pitch) * math.cos(arm.roll) -
            math.sin(arm.angle) * math.sin(arm.roll);
        expect(up, greaterThan(.65));
        expect(arm.palm.dx.abs(), greaterThan(arm.wrist.dx.abs()));
      }
    }
  });
}
