import 'dart:math' as math;
import 'dart:ui';

import 'mia_body_cues.dart';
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
}

typedef MiaBodyFrame = ({MiaArm left, MiaArm right, double shift, double lift});

/// Project a hinged, constant-length arm. The elbow leads the hand on a
/// lift; its forward reach shortens the projected length of the upper arm.
MiaArm _project(double side, _Target p, double shift, double lift) {
  const double humerus = 535;
  const double forearm = 465;
  final double dx = 42 + p.out;
  final double dz = 148 + p.reach;
  final Offset elbow = Offset(
    side * (341 + dx) + shift * .42,
    680 + math.sqrt(humerus * humerus - dx * dx - dz * dz) - lift,
  );
  final Offset goal = Offset(side * p.x + shift * .64, p.y - lift);
  final Offset raw = goal - elbow;
  final Offset delta = raw.distance > forearm - 4
      ? raw * ((forearm - 4) / raw.distance)
      : raw;
  final double z = math.sqrt(forearm * forearm - delta.distanceSquared);
  final double depth = z + dz;
  final double scale = .82 + depth / 6500;
  return MiaArm(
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
  double _shift = 0;
  double _lift = 0;

  MiaBodyFrame sample(double seconds, MiaBodyBeat beat) {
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
    final double sway = math.sin(1.11 * seconds);
    final double follow = 1 - math.exp(-dt / .065);
    final double w = beat.weight;
    final double drive = w * beat.side;
    _shift += (sway * 6 + drive * 23 - _shift) * follow;
    _lift +=
        (breath * 5 +
            w * (beat.action == StageAction.cheer ? 31 : 13) -
            _lift) *
        follow;
    _Target move(double side, _Target? old) {
      final bool lead = beat.side == side;
      final double t = beat.phase;
      final double arc = math.sin(math.pi * t);
      final double accent = math.sin(4 * math.pi * t) * arc;
      final double wave = math.sin(8 * math.pi * (t - .20)) * arc;
      final double pulse = math.sin(2 * math.pi * (t - .22));
      final double counter = accent * side;
      final _Target rest = _Target(
        183 + side * 9 + 4 * sway,
        1164 + 15 * side + breath * 3,
        -2.07 - .11 * side,
        2.73,
        pitch: 1.14,
        curl: .34 + .022 * breath,
        index: .205,
        thumb: .27,
        spread: .1,
      );
      final _Target other = _Target(
        190,
        1151 + 14 * accent,
        -1.97,
        2.66,
        pitch: 1.13,
        curl: .43,
        index: .26,
        thumb: .34,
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
      final _Target goal = switch (beat.action) {
        null => rest,
        StageAction.welcome =>
          !lead
              ? other
              : _Target(
                  470 + 30 * wave,
                  673 - 16 * accent,
                  .04 + .31 * wave,
                  .05 + .12 * wave,
                  pitch: .07,
                  curl: .04,
                  index: .015,
                  thumb: .1,
                  spread: .87,
                  out: 104,
                  reach: 194,
                ),
        StageAction.explain =>
          !lead
              ? other
              : _Target(
                  323 + 32 * pulse,
                  938 + 39 * accent,
                  -.77 + .25 * accent,
                  .78,
                  pitch: .68,
                  curl: .13 - .05 * accent,
                  spread: .34,
                  out: 38,
                  reach: 76,
                ),
        StageAction.open => show(361 + 74 * arc, 930 + 33 * side - 26 * accent),
        StageAction.point =>
          !lead
              ? other
              : _Target(
                  380 + 14 * pulse,
                  820 - 29 * accent,
                  .76 + .065 * accent,
                  1.92,
                  pitch: .13,
                  curl: .85,
                  index: 0,
                  thumb: .79,
                  spread: .03,
                  out: 29,
                  reach: 141,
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
              : _Target(
                  206,
                  772 + 5 * accent,
                  -.5,
                  2.30,
                  pitch: .09,
                  curl: .87,
                  index: .08,
                  thumb: .7,
                  spread: .06,
                  out: 6,
                  reach: 142,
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
        StageAction.drive => _Target(
          288,
          899 + counter * 55,
          -.28 + accent * .21,
          2.53,
          pitch: .42,
          curl: .88,
          index: .78,
          thumb: .68,
          reach: 94,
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
              : _Target(
                  228,
                  704 - 65 * pulse,
                  -.5,
                  2.61,
                  pitch: .31,
                  curl: .66,
                  index: .53,
                  thumb: .55,
                  out: 18,
                  reach: 175,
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
      final double bow = 4 * w * (1 - w);
      final _Target? launch = side < 0 ? _launchLeft : _launchRight;
      final double elapsed = ((seconds - _launchTime) / .56).clamp(0.0, 1.0);
      final _Target origin = launch == null
          ? rest
          : launch.towards(rest, elapsed * elapsed * (3 - 2 * elapsed));
      final _Target target = origin.towards(goal, w);
      final _Target swept = _Target(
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
      return old?.towards(swept, follow) ?? swept;
    }

    final _Target left = _left = move(-1, _left);
    final _Target right = _right = move(1, _right);
    return (
      left: _project(-1, left, _shift, _lift),
      right: _project(1, right, _shift, _lift),
      shift: _shift,
      lift: _lift,
    );
  }
}
