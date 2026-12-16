import 'dart:math' as math;
import 'dart:ui';

import 'mia_body_cues.dart';
import 'mia_motion_capture.dart';
import 'semantic_motion.dart';

/// Coordinates are in the 1402-unit studio frame, centred at the sternum.
/// Each arm has its own elbow excursion, wrist target and finger controls.
/// Positive local X is outwards. Angles run from vertical towards the side.
class _Target {
  const _Target(
    this.x,
    this.y,
    this.angle,
    this.roll, {
    this.pitch = .3,
    this.curl = .15,
    double? index,
    this.thumb = .25,
    this.spread = .3,
    this.out = 0,
    this.reach = 0,
  }) : index = index ?? curl;
  final double x;
  final double y;
  final double angle;
  final double roll;
  final double pitch;
  final double curl;
  final double index;
  final double thumb;
  final double spread;
  final double out;
  final double reach;

  _Target towards(_Target b, double u) {
    if (u <= 0) return this;
    if (u >= 1) return b;
    double mix(double a, double b) => a + (b - a) * u;
    return _Target(
      mix(x, b.x),
      mix(y, b.y),
      mix(angle, b.angle),
      mix(roll, b.roll),
      pitch: mix(pitch, b.pitch),
      curl: mix(curl, b.curl),
      index: mix(index, b.index),
      thumb: mix(thumb, b.thumb),
      spread: mix(spread, b.spread),
      out: mix(out, b.out),
      reach: mix(reach, b.reach),
    );
  }
}

class MiaArm {
  const MiaArm(
    this.shoulder,
    this.upperDepth,
    this.drape,
    this.elbow,
    this.wrist,
    this.depth,
    this.angle,
    this.pitch,
    this.roll,
    this.curl,
    this.index,
    this.thumb,
    this.spread,
    this.scale,
  );

  /// All projected joint centres share the portrait's coordinate system.
  /// Depth is measured towards the camera, relative to the clavicle.
  final Offset shoulder;
  final double upperDepth;

  /// Delayed fabric tension. A sleeve relaxes after the joint has stopped.
  final double drape;
  final Offset elbow;
  final Offset wrist;
  final double depth;
  final double angle;
  final double pitch;
  final double roll;
  final double curl;
  final double index;
  final double thumb;
  final double spread;
  final double scale;

  /// Project the palm centre with the same axes used by the hand mesh.
  Offset get palm {
    final double length = 106 * scale * math.cos(pitch);
    return wrist + Offset(math.sin(angle), -math.cos(angle)) * length;
  }
}

typedef MiaBodyFrame = ({MiaArm left, MiaArm right, double shift, double lift});

/// The clavicle rises first, followed by the upper arm, wrist and loose
/// material. Integrate in seconds so that slower displays don't slow the pose.
class _Shoulder {
  double elevation = 0;
  double drape = 0;
  double reach = 0;
  double lateral = 0;

  void advance(_Target goal, double load, double dt) {
    double follow(double from, double to, double tau) =>
        dt >= 1 ? to : from + (to - from) * (1 - math.exp(-dt / tau));
    elevation = follow(elevation, load, load > elevation ? .038 : .093);
    reach = follow(reach, goal.reach, .051);
    lateral = follow(lateral, goal.out, .056);
    drape = follow(drape, elevation, .107);
  }
}

/// Solve the upper and lower arm in 3D. The shader receives these exact
/// shoulder and elbow centres, even as the torso twists under a reach.
MiaArm _project(
  double side,
  _Target p,
  _Shoulder joint,
  double shift,
  double lift,
  double turn,
) {
  const double humerus = 535;
  const double forearm = 465;
  final double dx = 42 + joint.lateral;
  final double dz = 148 + joint.reach;
  // The clavicle pivots about the sternum and moves forward as the arm
  // reaches out. The opposite shoulder rolls back a little to balance it.
  final Offset shoulder = Offset(
    side * (341 - 14 * joint.elevation) + shift * .84,
    680 - lift - 29 * joint.elevation - 9 * side * turn,
  );
  final Offset elbow =
      shoulder +
      Offset(side * dx, math.sqrt(humerus * humerus - dx * dx - dz * dz));
  final Offset goal = Offset(
    side * p.x + shift * .64,
    p.y - lift - 11 * joint.elevation,
  );
  final Offset raw = goal - elbow;
  final Offset delta = raw.distance > forearm - 4
      ? raw * ((forearm - 4) / raw.distance)
      : raw;
  final double z = math.sqrt(forearm * forearm - delta.distanceSquared);
  final double depth = z + dz;
  final double scale = .82 + depth / 6500;
  return MiaArm(
    shoulder,
    dz,
    joint.drape,
    elbow,
    elbow + delta,
    depth,
    p.angle * side,
    p.pitch,
    p.roll * side,
    p.curl,
    p.index,
    p.thumb,
    p.spread,
    scale,
  );
}

/// Separate authored poses and timing: a greeting can be interrupted by a
/// question without snapping the hands back to rest for a single frame.
class MiaBodyRig {
  final MiaBodyCues cues = MiaBodyCues();
  _Target? _left;
  _Target? _right;
  _Target? _launchLeft;
  _Target? _launchRight;
  int? _serial;
  double _launchTime = 0;
  double _previousWeight = 0;
  double? _time;
  final _Shoulder _leftShoulder = _Shoulder();
  final _Shoulder _rightShoulder = _Shoulder();
  double _turn = 0;
  double _shift = 0;
  double _lift = 0;

  MiaBodyFrame sample(
    double seconds,
    MiaBodyBeat beat, {
    bool phoneCall = false,
    double motionScale = 1,
  }) {
    final double dt = _time == null || seconds < _time! ? 1 : seconds - _time!;
    if (_serial != beat.serial || dt >= 1) {
      // If the student interrupts an active movement, start the new reach
      // at the actual wrists instead of dropping them to the waist first.
      final bool interrupted = dt < .25 && _previousWeight > .12;
      _launchLeft = interrupted ? _left : null;
      _launchRight = interrupted ? _right : null;
      _serial = beat.serial;
      _launchTime = seconds;
    }
    _previousWeight = beat.weight;
    _time = seconds;
    final double breath = math.sin(
      1.49 * seconds + .21 * math.sin(.53 * seconds),
    );
    final double sway = phoneCall
        ? .36 * math.sin(.83 * seconds) + .22 * math.sin(.46 * seconds)
        : math.sin(1.11 * seconds);
    _Target move(double side) {
      final bool lead = beat.side == side;
      // Keep the supporting hand low during unilateral speech accents.
      final bool support =
          phoneCall && !lead && beat.action == StageAction.explain;
      final double w = support ? beat.weight * .16 : beat.weight;
      final double t = beat.phase;
      final double arc = math.sin(math.pi * t);
      final double accent = math.sin(4 * math.pi * t) * arc;
      final double pulse = math.sin(2 * math.pi * (t - .22));
      final double counter = accent * side;
      // One loose hand rests over the other. The lower hand cups the
      // fingers rather than mirroring the upper hand palm for palm.
      final _Target rest = _Target(
        121 + side * 14 + 2 * sway,
        1175 - 39 * side + breath * 3,
        side < 0 ? -1.71 : -2.08,
        side < 0 ? 1.97 : 2.74,
        pitch: side < 0 ? .79 : .87,
        curl: .46 + .018 * breath,
        index: side < 0 ? .38 : .29,
        thumb: .36,
        spread: .12,
      );
      final _Target other = _Target(
        175,
        1176 + 11 * accent,
        -1.94,
        2.46,
        pitch: .98,
        curl: .50,
        index: .36,
        thumb: .36,
        spread: .12,
      );
      _Target book(double y) => _Target(
        242,
        y,
        -1.01,
        1.11,
        pitch: .65,
        curl: .17,
        thumb: .21,
        spread: .25,
        out: 54,
        reach: 78,
      );
      _Target show(double x, double y) => _Target(
        x,
        y,
        .61 + .13 * accent,
        .60,
        pitch: .99,
        curl: .14,
        index: .09,
        spread: .44,
        out: 55,
        reach: 84,
      );
      _Target captured(
        MiaStroke stroke, {
        required double roll,
        required double pitch,
        required double curl,
        double? index,
        double thumb = .25,
        double spread = .3,
      }) {
        final MiaStrokePose pose = stroke.sample(t);
        return _Target(
          pose.x,
          pose.y,
          pose.angle,
          stroke == MiaStroke.wave ? roll + pose.angle * .34 : roll,
          pitch: pitch,
          curl: curl,
          index: index,
          thumb: thumb,
          spread: spread,
          out: pose.out,
          reach: pose.reach,
        );
      }

      final _Target goal = switch (beat.action) {
        null => rest,
        StageAction.welcome =>
          !lead
              ? other
              : captured(
                  MiaStroke.wave,
                  roll: .05,
                  pitch: .07,
                  curl: .04,
                  index: .015,
                  thumb: .1,
                  spread: .87,
                ),
        StageAction.explain =>
          !lead
              ? other
              : captured(
                  MiaStroke.explain,
                  roll: 1.29,
                  pitch: .88,
                  curl: .13 - .05 * accent,
                  spread: .34,
                ),
        StageAction.open => captured(
          lead ? MiaStroke.offer : MiaStroke.respond,
          roll: 2.08,
          pitch: 2.28,
          curl: .14,
          index: .09,
          spread: .44,
        ),
        StageAction.point =>
          !lead
              ? other
              : captured(
                  MiaStroke.point,
                  roll: 1.92,
                  pitch: .13,
                  curl: .85,
                  index: 0,
                  thumb: .79,
                  spread: .03,
                ),
        StageAction.listen =>
          !lead
              ? other
              : _Target(
                  365,
                  656 + 12 * accent,
                  -.17,
                  .42,
                  pitch: .08,
                  curl: .16,
                  index: .11,
                  thumb: .4,
                  spread: .24,
                  out: 101,
                  reach: 196,
                ),
        StageAction.think =>
          !lead
              ? other
              : captured(
                  MiaStroke.think,
                  roll: 2.30,
                  pitch: .09,
                  curl: .87,
                  index: .08,
                  thumb: .7,
                  spread: .06,
                ),
        StageAction.support =>
          !lead
              ? show(410, 1030)
              : _Target(
                  224,
                  936 + 19 * pulse,
                  -1.05,
                  3.02,
                  pitch: .17,
                  curl: .08,
                  spread: .12,
                  reach: 44,
                ),
        StageAction.cheer =>
          !lead
              ? other
              : _Target(
                  383,
                  842 - 42 * accent,
                  -1.22,
                  2.94,
                  pitch: .42,
                  curl: 1,
                  index: 1,
                  thumb: 0,
                  spread: 1,
                  out: 9,
                  reach: 129,
                ),
        StageAction.read => book(1000 + 10 * counter),
        StageAction.drive => captured(
          lead ? MiaStroke.steer : MiaStroke.follow,
          roll: 2.53,
          pitch: .42,
          curl: .88,
          index: .78,
          thumb: .68,
        ),
        StageAction.photo => _Target(
          311,
          742 + 12 * accent,
          -.73,
          3.04,
          pitch: .11,
          curl: .82,
          index: .06,
          thumb: .04,
          spread: .65,
          out: 63,
          reach: 169,
        ),
        StageAction.sleep => _Target(
          beat.side * side * 220 + 24,
          737 - 40 * side,
          lead ? -.05 : -.69,
          lead ? 2.10 : 1.95,
          pitch: .17,
          curl: .09,
          thumb: .55,
          spread: 0,
          out: lead ? 76 : -112,
          reach: 235,
        ),
        StageAction.lift => book(1078 - 209 * arc),
        StageAction.search =>
          !lead
              ? other
              : _Target(
                  371,
                  672 + 28 * accent,
                  -.68,
                  2.66,
                  pitch: .21,
                  curl: .11,
                  thumb: .34,
                  spread: .13,
                  out: 109,
                  reach: 207,
                ),
        StageAction.walk => _Target(
          306 + 13 * counter,
          1002 + 122 * counter,
          -.72 + .32 * counter,
          2.16,
          pitch: .63,
          curl: .62,
          thumb: .56,
          reach: 80,
        ),
        StageAction.shiver => _Target(
          93 + 9 * counter,
          966 + 15 * counter + 69 * side,
          -1.1,
          2.85,
          pitch: .35,
          curl: .28,
          thumb: .35,
          out: -36,
          reach: 56,
        ),
        StageAction.time =>
          lead
              ? _Target(
                  145,
                  847 + 20 * accent,
                  -1.92,
                  2.94,
                  pitch: .35,
                  curl: .78,
                  index: .12,
                  thumb: .64,
                  spread: .08,
                  reach: 96,
                )
              : const _Target(
                  106,
                  1044,
                  -1.62,
                  2.94,
                  pitch: .57,
                  curl: .34,
                  thumb: .51,
                ),
        StageAction.drink =>
          !lead
              ? other
              : captured(
                  MiaStroke.sip,
                  roll: 2.61,
                  pitch: .31,
                  curl: .66,
                  index: .53,
                  thumb: .55,
                ),
        StageAction.eat =>
          !lead
              ? book(1078)
              : _Target(
                  185,
                  924 - 185 * arc,
                  -.68,
                  2.46,
                  pitch: .24,
                  curl: .52,
                  index: .4,
                  thumb: .44,
                  reach: 137,
                ),
        StageAction.wash => _Target(
          186 + 72 * counter,
          1007 + 54 * side + 13 * accent,
          -1.4 + .14 * counter,
          side > 0 ? 3.08 : .34,
          pitch: .44,
          curl: .17,
          spread: .1,
          reach: 73,
        ),
      };
      // The hands separate on departure and return along a shallow arc.
      final double bow = (phoneCall ? 1.1 : 4.0) * w * (1 - w);
      final _Target? launch = side < 0 ? _launchLeft : _launchRight;
      final double elapsed = ((seconds - _launchTime) / .56).clamp(0.0, 1.0);
      final _Target origin = launch == null
          ? rest
          : launch.towards(rest, elapsed * elapsed * (3 - 2 * elapsed));
      final _Target target = origin.towards(goal, w);
      return _Target(
        target.x + 38 * bow,
        target.y - 26 * bow,
        target.angle,
        target.roll,
        pitch: target.pitch + .12 * bow,
        curl: target.curl,
        index: target.index,
        thumb: target.thumb,
        spread: target.spread,
        out: target.out + 15 * bow,
        reach: target.reach,
      );
    }

    final _Target leftGoal = move(-1);
    final _Target rightGoal = move(1);
    // Drive the thorax with the difference in actual reach. Both hands
    // lifting the same book must not tip the teacher to the leading side.
    double load(_Target p) =>
        ((1133 - p.y).clamp(0.0, 540.0) * .00102 +
                p.reach * .0019 +
                p.out.abs() * .00095)
            .clamp(0.0, 1.0);
    final double leftLoad = load(leftGoal);
    final double rightLoad = load(rightGoal);
    _leftShoulder.advance(leftGoal, leftLoad, dt);
    _rightShoulder.advance(rightGoal, rightLoad, dt);
    final double balance = rightLoad - leftLoad;
    final double effort = (leftLoad + rightLoad) * .5;
    final double follow = dt >= 1
        ? 1
        : 1 - math.exp(-dt / (phoneCall ? .108 : .079));
    _turn += (balance - _turn) * follow;
    // Reduce the accompanying weight transfer in compact reading tiles.
    // Scale the torso driver before projecting both arms so their joint
    // centres stay registered with the garment even during a large reach.
    final double gain = motionScale.clamp(0.0, 1.0);
    _shift += (gain * (sway * 5 + 22 * _turn) - _shift) * follow;
    _lift += (gain * (breath * 5 + effort * 11) - _lift) * follow;
    _Target track(_Target? old, _Target goal) =>
        old == null || dt >= 1 ? goal : old.towards(goal, follow);
    final _Target left = _left = track(_left, leftGoal);
    final _Target right = _right = track(_right, rightGoal);
    return (
      left: _project(-1, left, _leftShoulder, _shift, _lift, _turn),
      right: _project(1, right, _rightShoulder, _shift, _lift, _turn),
      shift: _shift,
      lift: _lift,
    );
  }
}
