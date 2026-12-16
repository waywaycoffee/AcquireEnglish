import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import '../../domain/mia_body.dart';

/// Wrist space uses the same units as the full portrait. Positive local Y
/// follows the middle finger and positive Z comes out of the palm. Mirroring
/// changes the hand, not the direction of the light or the sign of roll.
void paintMiaHand(
  Canvas canvas, {
  required Offset wrist,
  Offset? elbow,
  required double side,
  required double angle,
  required double pitch,
  required double roll,
  required double curl,
  required double indexCurl,
  required double thumbCurl,
  required double spread,
  required double scale,
  MiaArm? covering,
  double contact = 0,
}) {
  if (scale <= 0) return;
  final double grip = curl.clamp(0.0, 1.0);
  final double pointer = indexCurl.clamp(0.0, 1.0);
  final double thumb = thumbCurl.clamp(0.0, 1.0);
  _hand
    ..cover(covering, side, contact)
    // The teacher's left hand is on the viewer's right, with the
    // thumb pointing inward when she shows us the palm.
    ..orient(wrist, elbow, -side, angle, pitch, roll, scale)
    ..palm(grip, pointer, thumb)
    ..fingers(grip, pointer, thumb, spread.clamp(0.0, 1.0))
    ..draw(canvas);
}

// Synchronous scratch buffers, reused by both hands. Vertices.raw copies the
// buffers into an immutable draw command before the next hand is posed.
final _HandMesh _hand = _HandMesh();

class _V {
  const _V(this.x, this.y, this.z);
  final double x;
  final double y;
  final double z;
  _V operator +(_V b) => _V(x + b.x, y + b.y, z + b.z);
  _V operator -(_V b) => _V(x - b.x, y - b.y, z - b.z);
  _V operator *(double f) => _V(x * f, y * f, z * f);
  _V cross(_V v) => _V(y * v.z - z * v.y, z * v.x - x * v.z, x * v.y - y * v.x);
  _V get unit => this * (1 / math.sqrt(x * x + y * y + z * z + 1e-9));
}

/// Metacarpal joint, proximal and distal hinges, and fingertip. Local hand
/// coordinates make these contacts independent of camera, scale and roll.
class _Digit {
  const _Digit(
    this.a,
    this.b,
    this.c,
    this.d,
    this.axis,
    this.radius,
    this.flex,
  );
  factory _Digit.finger(
    double x,
    double y,
    double length,
    double radius,
    double curl,
    double fan,
    double spread,
    double thumb,
  ) {
    final double angle = fan * (.16 + .84 * spread) * (1 - curl);
    final double s = math.sin(angle);
    final double c = math.cos(angle);
    final _V root = _V(x, y, 5 + 8 * curl);
    final double first = length * .46;
    final double second = length * .29;
    final double last = length * .25;
    // As the hand closes the fingers settle into an arch. The outer
    // fingertips converge towards the middle while the knuckles stay put.
    final double close = curl * curl;
    final double convergence = -.072 * close * x / 55;
    final double inward = math.sin(convergence);
    final double forward = math.cos(convergence);
    final double m = 1.36 * curl;
    final double p = m + 1.94 * curl;
    double d = p + .95 * curl;
    final _V pip =
        root + _V(s * math.cos(m), c * math.cos(m), math.sin(m)) * first;
    _V bend(double t) => _V(
      s * math.cos(t) * forward + c * inward,
      c * math.cos(t) * forward - s * inward,
      math.sin(t) * forward,
    );
    final _V dip = pip + bend(p) * second;
    // At full flexion a pad meets the palm before the fingertip centre.
    // Stop the DIP hinge at the tangent angle instead of translating the
    // fingertip, which would shorten the distal bone. The thenar pad rises
    // when the thumb is opposed.
    if (d > math.pi) {
      final double floor = switch (x) {
        > 40 => 38 + 12 * thumb,
        < -40 => 35,
        _ => 32,
      };
      final double pad =
          (dip.z - floor - radius * .47) / (last * .91 * forward);
      final double limit = math.pi + math.asin(pad.clamp(0.0, 1.0));
      d = math.min(d, limit);
    }
    return _Digit(
      root,
      pip,
      dip,
      dip + bend(d) * last,
      _V(c, -s, 0),
      radius,
      curl,
    );
  }

  final _V a;
  final _V b;
  final _V c;
  final _V d;
  final _V axis;
  final double radius;
  final double flex;

  /// Radius of the opposing digital pad measured along a cross section.
  /// Project onto each of the three bones and keep the closest surface.
  void support(_V point, _Contact contact) {
    contact
      ..consider(point, a, b, radius, .99, .9)
      ..consider(point, b, c, radius, .9, .76)
      ..consider(point, c, d, radius, .76, .48);
  }
}

/// Reused for one ring of vertices. A single contact plane flattens each
/// side of the soft pad, leaving the opposite side and the nail free.
class _Contact {
  double gap = 0;
  double nx = 0;
  double nz = 0;
  double limit = 0;
  double weight = 0;
  double _x = 0;
  double _y = 0;
  double _z = 0;

  void consider(_V p, _V a, _V b, double radius, double from, double to) {
    final double x = a.x - p.x;
    final double y = a.y - p.y;
    final double z = a.z - p.z;
    final double dx = b.x - a.x;
    final double dy = b.y - a.y;
    final double dz = b.z - a.z;
    final double t =
        (-(x * dx + y * dy + z * dz) / (dx * dx + dy * dy + dz * dz + 1e-6))
            .clamp(0.0, 1.0);
    final double sx = x + dx * t;
    final double sy = y + dy * t;
    final double sz = z + dz * t;
    final double r = radius * (from + (to - from) * t);
    final double squared = sx * sx + sy * sy + sz * sz;
    if (gap + r <= 0 || squared >= (gap + r) * (gap + r)) return;
    final double length = math.sqrt(squared + 1e-6);
    gap = length - r;
    _x = sx / length;
    _y = sy / length;
    _z = sz / length;
  }

  void solve(_V centre, _V across, _V front, double width, _Digit? neighbor) {
    gap = width + 19;
    weight = 0;
    if (neighbor == null) return;
    neighbor.support(centre, this);
    if (gap >= width + 19) return;
    nx = _x * across.x + _y * across.y + _z * across.z;
    nz = _x * front.x + _y * front.y + _z * front.z;
    limit = math.max(.70 * width, (gap + width) * .5);
    final double proximity = ((width + 19 - gap) / 21).clamp(0.0, 1.0);
    weight = proximity * proximity * (3 - 2 * proximity);
  }
}

typedef _PalmVertex = ({
  _V p,
  _V n,
  double tone,
  double blush,
  double pressure,
  double pad,
});

/// Soft contact footprint of the nearer hand. Rasterise the posed bones once
/// into a 6 KB field. Only the far hand's skin samples it, so no background
/// or sleeve is tinted and there is no saveLayer or image blur per frame.
class _Footprint {
  static const int _n = 39;
  static const double _cell = 14;
  final Float32List _map = Float32List(_n * _n);
  double _dx = 0;
  double _dy = 0;
  double _step = 0;
  double strength = 0;

  void reset(Offset anchor, double scale, double weight) {
    strength = weight;
    _step = 1 / (_cell * scale);
    _dx = 19 - (anchor.dx + scale * 9) * _step;
    _dy = 19 - (anchor.dy + scale * 12) * _step;
    _map.fillRange(0, _map.length, 0);
  }

  void patch(double px, double py, double radius) {
    final double cx = px * _step + _dx;
    final double cy = py * _step + _dy;
    final double r = radius / _cell;
    final double edge = r + 2;
    final double falloff = 1 / (edge * edge - r * r);
    final int last = math.min(_n - 1, (cy + edge).floor());
    final int right = math.min(_n - 1, (cx + edge).floor());
    final int left = math.max(0, (cx - edge).ceil());
    for (int y = math.max(0, (cy - edge).ceil()); y <= last; y++) {
      final double end = edge * edge - (y - cy) * (y - cy);
      for (int x = left; x <= right; x++) {
        final double t = ((end - (x - cx) * (x - cx)) * falloff).clamp(
          0.0,
          1.0,
        );
        final int i = y * _n + x;
        _map[i] = math.max(_map[i], t * t * (3 - 2 * t));
      }
    }
  }

  double sample(double px, double py) {
    final double x = px * _step + _dx;
    final double y = py * _step + _dy;
    if (x < 0 || y < 0 || x >= _n - 1 || y >= _n - 1) return 0;
    final int i = x.floor();
    final int j = y.floor();
    final int k = j * _n + i;
    final double u = x - i;
    final double v = y - j;
    return strength *
        ((1 - v) * (_map[k] * (1 - u) + _map[k + 1] * u) +
            v * (_map[k + _n] * (1 - u) + _map[k + _n + 1] * u));
  }
}

class _HandMesh {
  static const int _sides = 14;
  // One palm plus five sets of skin and nail strips. The typed buffers
  // are allocated only once, never in the motion loop.
  static final int _capacity =
      _palmSides * _palmRows.length + 5 * (18 * _sides + 7 * 7);
  static const int _buckets = 768;
  static final List<double> _sin = List<double>.generate(
    _sides,
    (int i) => math.sin(i * 2 * math.pi / _sides),
  );
  static final List<double> _cos = List<double>.generate(
    _sides,
    (int i) => math.cos(i * 2 * math.pi / _sides),
  );
  final Float32List _xy = Float32List(2 * _capacity);
  final Float32List _z = Float32List(_capacity);
  final Int32List _color = Int32List(_capacity);
  final Uint16List _tris = Uint16List(_capacity * 6);
  final Int16List _first = Int16List(_buckets);
  final Int16List _next = Int16List(_capacity * 2);
  final Uint16List _ordered = Uint16List(_capacity * 6);
  final Paint _paint = Paint();
  int _points = 0;
  int _faces = 0;
  double _x = 0;
  double _y = 0;
  double _scale = 1;
  double _side = 1;
  late _V _right;
  late _V _up;
  late _V _near;
  double _armNx = 0;
  double _armNy = 0;
  double _key = 0;
  bool _hasArm = false;

  final _Footprint _cover = _Footprint();

  void cover(MiaArm? arm, double side, double contact) {
    _cover.strength = 0;
    if (arm == null || arm.scale <= 0 || contact <= 0) return;
    // The opposite hand is mirrored relative to the one about to be drawn.
    orient(arm.wrist, null, side, arm.angle, arm.pitch, arm.roll, arm.scale);
    _cover.reset(arm.palm, arm.scale, .22 * contact.clamp(0.0, 1.0));
    _patch(const _V(0, 10, 0), 40);
    for (int x = -1; x <= 1; x++) {
      _patch(_V(x * 32, 62, 0), 38);
      _patch(_V(x * 43, 116, 0), 34);
    }
    fingers(arm.curl, arm.index, arm.thumb, arm.spread, silhouette: true);
  }

  void _patch(_V p, double r) {
    _cover.patch(
      _x + _scale * (p.x * _right.x + p.y * _right.y + p.z * _right.z),
      _y - _scale * (p.x * _up.x + p.y * _up.y + p.z * _up.z),
      r,
    );
  }

  void _printFinger(_Digit f) {
    _patch(f.a, f.radius);
    _patch((f.a + f.b) * .5, f.radius);
    _patch(f.b, f.radius * .90);
    _patch((f.b + f.c) * .5, f.radius * .81);
    _patch(f.c, f.radius * .76);
    _patch(f.c * .27 + f.d * .73, f.radius * .67);
  }

  void orient(
    Offset wrist,
    Offset? elbow,
    double side,
    double angle,
    double pitch,
    double roll,
    double scale,
  ) {
    _x = wrist.dx;
    _y = wrist.dy;
    _scale = scale;
    _side = side;
    _hasArm = elbow != null;
    if (elbow != null) {
      final Offset delta = wrist - elbow;
      final double d = delta.distance;
      _armNx = d < 1 ? 1 : -delta.dy / d;
      _armNy = d < 1 ? 0 : delta.dx / d;
      _key = -.68 * _armNx - .73 * _armNy;
    }
    _points = _faces = 0;
    _first.fillRange(0, _buckets, -1);
    final double c = math.cos(angle);
    final double s = math.sin(angle);
    final double cp = math.cos(pitch);
    final double sp = math.sin(pitch);
    final double cr = math.cos(roll);
    final double sr = math.sin(roll);
    _right = _V(side * (c * cr + s * sp * sr), s * cp, c * sr - s * sp * cr);
    _up = _V(side * (c * sp * sr - s * cr), c * cp, -c * sp * cr - s * sr);
    _near = _V(-side * cp * sr, sp, cp * cr);
  }

  void _point(
    double x,
    double y,
    double z,
    double normalX,
    double normalY,
    double normalZ,
    double tone,
    double blush, {
    bool nail = false,
    double white = 0,
  }) {
    final int i = _points++;

    final double px = x * _right.x + y * _right.y + z * _right.z;
    final double py = -(x * _up.x + y * _up.y + z * _up.z);
    _xy[2 * i] = _x + _scale * px;
    _xy[2 * i + 1] = _y + _scale * py;
    final double nx =
        normalX * _right.x + normalY * _right.y + normalZ * _right.z;
    final double ny = normalX * _up.x + normalY * _up.y + normalZ * _up.z;
    final double nz = normalX * _near.x + normalY * _near.y + normalZ * _near.z;
    // A narrow depth bias keeps the nail over the distal phalanx even
    // when the fingertip rolls towards the camera.
    _z[i] =
        x * _near.x + y * _near.y + z * _near.z + (nail ? 3.1 + 3.3 * nz : 0);

    final double diffuse = (-.43 * nx + .45 * ny + .78 * nz).clamp(-.45, 1.0);
    final double half = (.93 * nz - .23 * nx + .27 * ny).clamp(0.0, 1.0);
    final double g = half * half * half * half;
    final double specular = nail ? 24 * g * g * g * g * g * g : 11 * g * g * g;
    // Warm light transmitted through thin tissue softens the terminator.
    // Tiny tonal variations are indexed by vertex and move with the skin.
    final double rim = 1 - nz.clamp(0.0, 1.0);
    final double pigment = nail ? 0 : (((i * 37) ^ (i >> 2)) & 7) * .52 - 1.8;
    final double wrist = ((29 - y) / 43).clamp(0.0, 1.0);
    final double light =
        (55 * diffuse + 20 * nz - 7 + tone + specular + pigment) * (1 - wrist) +
        wrist * (44 + 13 * nz + 11 * diffuse);
    // The translucent pink nail bed grades into a slightly ivory free edge.
    double red =
        172 + .96 * light + 3.5 * blush + 5 * rim + (nail ? 9 + 4 * white : 0);
    double green =
        122 + 1.06 * light - 10 * blush + (nail ? 2 + 21 * white : 0);
    double blue = 96 + 1.07 * light - 4 * blush + (nail ? 16 + 22 * white : 0);
    // The distal palm and the roots of the fingers form a continuous
    // surface. Share their lighting over the web, before the digits spread.
    if (y > 108 && y < 204 && z.abs() < 54 && !nail) {
      final double web =
          ((y - 108) / 30).clamp(0.0, 1.0) *
          ((204 - y) / 41).clamp(0.0, 1.0) *
          ((54 - z.abs()) / 27).clamp(0.0, 1.0) *
          ((90 - x.abs()) / 20).clamp(0.0, 1.0);
      final double blend = .89 * web * web * (3 - 2 * web);
      final double along = ((y - 146) / 35).clamp(-1.0, 1.0);
      final double roll = _near.z * (-.43 * _right.z + .45 * _up.z);
      final double rise = (x / 68) * (-.43 * _right.x + .45 * _up.x);
      // The four metacarpals sit about 38 studio units apart. The
      // shallow valleys catch less light than the ridges on either side.
      final double valley = math.cos(math.pi * x / 19);
      final double knuckle =
          47 +
          14 * roll +
          12 * _near.z.abs() +
          14 * rise -
          5 * along -
          5 * valley +
          pigment;
      red += blend * (174 + .96 * knuckle - red);
      green += blend * (119 + 1.06 * knuckle - green);
      blue += blend * (95 + 1.07 * knuckle - blue);
    }
    // Keep the carpal overlap opaque. Interpolate the forearm's studio
    // colours along its projected normal, independent of the hand's roll.
    // A foreshortened hand needs this transition farther into the palm.
    if (_hasArm && y < 157 && z < 62) {
      final double longitudinal = px * _armNy - py * _armNx;
      final double cross = (px * _armNx + py * _armNy) / 76.3;
      final double along = ((105 - longitudinal) / 108).clamp(0.0, 1.0);
      final double radial = ((1.2 - cross.abs()) / .55).clamp(0.0, 1.0);
      final double blend =
          along *
          radial *
          ((157 - y) / 122).clamp(0.0, 1.0) *
          ((62 - z) / 20).clamp(0.0, 1.0);
      final double u = blend * blend * (3 - 2 * blend);
      final double sideLight = ((cross - .04) / .56).clamp(-1.0, 1.0) * _key;
      final double falloff = ((cross.abs() - .56) / .44).clamp(0.0, 1.0);
      red += u * (228 + 16 * sideLight - 34 * falloff - red);
      green += u * (181 + 23.5 * sideLight - 42 * falloff - green);
      blue += u * (158 + 24.5 * sideLight - 40 * falloff - blue);
    }
    if (_cover.strength > 0) {
      final double shadow = _cover.sample(_xy[2 * i], _xy[2 * i + 1]);
      red *= 1 - shadow * .76;
      green *= 1 - shadow;
      blue *= 1 - shadow * 1.07;
    }
    _color[i] =
        0xff000000 |
        (red.round().clamp(0, 255) << 16) |
        (green.round().clamp(0, 255) << 8) |
        blue.round().clamp(0, 255);
  }

  // Cull back-facing facets and bucket by mean depth in orthographic space.
  // No per-frame sort or collection of individual Canvas paths is needed.
  void _triangle(int a, int b, int c) {
    final double x = _xy[2 * a];
    final double y = _xy[2 * a + 1];
    final double area =
        (_xy[2 * b] - x) * (_xy[2 * c + 1] - y) -
        (_xy[2 * b + 1] - y) * (_xy[2 * c] - x);
    if (area * _side >= 0) return;
    final int bin = (_buckets / 2 + (_z[a] + _z[b] + _z[c]) * .38)
        .floor()
        .clamp(0, _buckets - 1);
    final int i = _faces++;
    _next[i] = _first[bin];
    _first[bin] = i;
    _tris[3 * i] = a;
    _tris[3 * i + 1] = b;
    _tris[3 * i + 2] = c;
  }

  void _join(int count, {bool wrap = true}) {
    for (int i = 0; i < (wrap ? count : count - 1); i++) {
      final int a = _points - 2 * count + i;
      final int b = i == count - 1 ? a - i : a + 1;
      _triangle(a, b, a + count);
      _triangle(b, b + count, a + count);
    }
  }

  // Cross sections along the hand, in wrist space. The two long palm
  // creases follow their own curved strips, not a flat screen overlay.
  static const int _palmSides = 36;
  static const List<(double, double, double)> _palmRows =
      <(double, double, double)>[
        (-23, .1, .1),
        (-15, 44, 25),
        (0, 50, 29),
        (15, 54, 30),
        (29, 59, 32),
        (48, 67, 34),
        (68, 73, 31),
        (84, 76, 28),
        (89, 76, 28),
        (94, 76, 28),
        (108, 77, 29),
        (112, 77, 30),
        (117, 77, 30),
        (129, 77, 30),
        (141, 76, 29),
        (152, 71, 24),
        (163, 63, 19),
        (171, 50, 12),
        (177, 28, 6),
        (179, .1, .1),
      ];

  // The local relief, pigment, knuckle ridges and crease normals do not
  // change with wrist rotation. Bake them once for both hands.
  static final List<_PalmVertex> _palm = List<_PalmVertex>.generate(
    _palmRows.length * _palmSides,
    (int k) {
      final int row = k ~/ _palmSides;
      final (double y, double width, double depth) = _palmRows[row];
      final double theta = (k % _palmSides) * (math.pi * 2 / _palmSides);
      final double u = math.sin(theta);
      final double v = math.cos(theta);
      final double web = u > 0
          ? 11 * u * u * u * u * math.exp(-math.pow((y - 74) / 30, 2))
          : 0;
      final double x = width * u + ((y - 141) * .55).clamp(0.0, 14.0) + web;
      final double arch = math.max(0, 1 - (y - 93).abs() / 90);
      final double lift = arch * u * u * 9;
      double ny = y > 141
          ? (y - 141) / 85
          : y < 0
          ? .017 * y
          : .03;
      double nx = u * depth / width;
      // Round each metacarpal separately as it meets the proximal
      // phalanx. Keeping a single flat rim here cuts across all four roots.
      final double cap = ((y - 118) / 61).clamp(0.0, 1.0);
      final double peak = math.cos(math.pi * x / 19.2);
      double hy = y - cap * (10 + .0035 * x * x - .1 * x + 5.8 * peak);
      double nz = v * depth * (1 - .68 * cap) + lift;
      double shade = -2;
      double blush = 0;
      double thenar = 0;
      if (v > 0) {
        // The thumb and little-finger pads frame a shallow palmar hollow.
        final double pad = math.exp(-math.pow((y - 59) / 47, 2));
        final double curve = u - .04;
        final double padHeight = pad * v * (19 * curve * curve - 5);
        nz += padHeight;
        nx -= (.22 * arch * u + .34 * pad * curve) * v;
        final double ridge = math.exp(-math.pow((y - 137) / 16, 2));

        final double lineX = (y - 54) * (y - 54) * .009 + 8;
        final double root = math.exp(-math.pow((x - lineX) / 8, 2)) * pad;
        thenar = v * pad * math.exp(-math.pow((x - 43) / 24, 2));
        // Taper the major creases at opposite sides of the arch. Stagger
        // their paths and vary their depths instead of cutting parallel bands.
        if (row >= 7 && row <= 9) hy += v * (16 * u - 5 * u * u - 2);
        if (row >= 10 && row <= 12) hy -= v * (3 * u + 3 * u * u + 1);
        final double crease = row == 8
            ? (1 + 1.5 * u).clamp(0.0, 1.0)
            : row == 11
            ? (1 - 1.5 * u).clamp(0.0, 1.0)
            : 0;
        final double contact = math.max(0, 1 - (y - 96).abs() / 85);
        shade +=
            v * (4 * ridge + padHeight - 12 * crease - 15 * root - 5 * contact);
        ny += v * (thenar * .15 - .08 * ridge);
        blush =
            (pad * (.4 + .73 * u * u) +
                ridge * .66 +
                .27 * crease +
                .62 * root) *
            v;
      } else {
        // The extensor tendons converge towards the wrist. Dorsal knuckles
        // become more pronounced in a fist and catch different light.
        final double ky = 143 + .13 * x - .003 * x * x;
        final double knuckles = math.exp(-math.pow((y - ky) / 19, 2));
        final double tendon = math.exp(-math.pow((y - 95) / 49, 2));
        final double a = math.pi * x / (13 + .048 * y);
        final double height = (3.7 * knuckles + 1.25 * tendon) * v;
        nz += (1 - math.cos(a)) * height;
        nx += math.sin(a) * height * .082;
        hy += 2.6 * (1 - math.cos(a)) * knuckles;
        shade += v * (4 * tendon * math.cos(a) + 2 * knuckles);
        blush = -v * knuckles * .61;
      }
      final _V n = _V(nx, ny, v).unit;
      final double pressure = v * (1 - (y - 103).abs() / 66).clamp(0.0, 1.0);
      return (
        p: _V(x, hy, nz),
        n: n,
        tone: shade,
        blush: blush,
        pressure: pressure,
        pad: thenar,
      );
    },
    growable: false,
  );

  void palm(double curl, double index, double thumb) {
    for (int i = 0; i < _palm.length; i++) {
      final _PalmVertex vertex = _palm[i];
      final _V p = vertex.p;
      final _V n = vertex.n;
      final double flex =
          curl + (index - curl) * ((p.x - 20) / 26).clamp(0.0, 1.0);
      final double shade = vertex.pressure > 0
          ? (flex * flex * 28 + thumb * 8) * vertex.pressure
          : -2.2 * flex * vertex.pressure;
      _point(
        p.x,
        p.y,
        p.z + 6 * flex * vertex.pressure + vertex.pad * (12 + thumb * 13),
        n.x,
        n.y,
        n.z,
        vertex.tone - shade,
        vertex.blush,
      );
      if (i >= _palmSides && (i + 1) % _palmSides == 0) _join(_palmSides);
    }
  }

  final _Contact _outer = _Contact();
  final _Contact _inner = _Contact();
  final _Contact _opposing = _Contact();

  void fingers(
    double curl,
    double index,
    double thumb,
    double spread, {
    bool silhouette = false,
  }) {
    final _Digit pointer = _Digit.finger(
      55,
      140,
      157,
      20.4,
      index,
      .25,
      spread,
      thumb,
    );
    final _Digit middle = _Digit.finger(
      17,
      145,
      171,
      21.1,
      curl,
      .033,
      spread,
      thumb,
    );
    final _Digit ring = _Digit.finger(
      -21,
      139,
      161,
      19.8,
      math.min(1, curl * 1.04),
      -.18,
      spread,
      thumb,
    );
    final _Digit little = _Digit.finger(
      -55,
      122,
      137,
      17.2,
      math.min(1, curl * 1.10),
      -.45,
      spread,
      thumb,
    );

    // Opposition follows an arc: first clear the index, then cross towards
    // the middle finger. A partially closed fist is deeper than a tight
    // fist, so the thumb needs extra clearance during the approach.
    final double reach = spread * (1 - thumb);
    final double raised = reach * index * curl;
    final double press = math.max(index, curl);
    final double arc = 4 * thumb * (1 - thumb);
    final double lift = arc * press;
    const _V base = _V(24, 18, 2);
    final _V knuckle = _V(
      72 + 11 * reach + 10 * thumb + raised * 6 + 14 * lift,
      82 - 8 * reach,
      17 + 55 * thumb + 14 * lift,
    );
    final _V freeJoint = _V(
      87 + 28 * reach - 48 * thumb + 36 * raised + 27 * lift,
      132 - 26 * reach - 12 * thumb - 29 * raised,
      26 + 95 * thumb + 42 * lift,
    );
    final _V freeEnd = _V(
      90 + 46 * reach - 100 * thumb + 65 * raised + 20 * lift,
      179 - 35 * reach - 36 * thumb - 64 * raised,
      31 + 92 * thumb + 58 * lift,
    );
    // Pointing frees the space where the index used to be. The thumb pad
    // rests against the middle finger instead of hovering above that gap.
    final double brace = math.max(0, curl - index) * math.min(1, thumb * 1.6);
    final _V settle = (middle.c + const _V(-7, -3, 21) - freeEnd) * brace;
    final _V joint = freeJoint + settle * .61;
    final _V end = freeEnd + settle;
    final _Digit opposed = _Digit(
      base,
      knuckle,
      joint,
      end,
      _V(.8 - 1.65 * thumb, -.55, .3 * thumb).unit,
      24,
      thumb,
    );
    if (silhouette) {
      _printFinger(pointer);
      _printFinger(middle);
      _printFinger(ring);
      _printFinger(little);
      _printFinger(opposed);
      return;
    }
    _digit(pointer, outer: middle, opposing: opposed);
    _digit(middle, inner: pointer, outer: ring, opposing: opposed);
    _digit(ring, inner: middle, outer: little, opposing: opposed);
    _digit(little, inner: ring);
    _digit(opposed, thumb: true, outer: pointer, inner: middle, opposing: ring);
  }

  void _digit(
    _Digit finger, {
    bool thumb = false,
    _Digit? outer,
    _Digit? inner,
    _Digit? opposing,
  }) {
    final _V a = finger.a;
    final _V b = finger.b;
    final _V c = finger.c;
    final _V d = finger.d;
    final _V axis = finger.axis;
    final double radius = finger.radius;
    final double curl = finger.flex;
    final _V one = (b - a).unit;
    final _V two = (c - b).unit;
    final _V three = (d - c).unit;

    void ring(
      _V center,
      _V dir,
      double r, {
      double shade = 0,
      double tip = 0,
      double joint = 0,
      double blush = 0,
      bool first = false,
      double web = 0,
    }) {
      final _V front = axis.cross(dir).unit;
      final _V across = dir.cross(front);
      final double width = r * radius;
      _outer.solve(center, across, front, width, outer);
      _inner.solve(center, across, front, width, inner);
      _opposing.solve(center, across, front, width, opposing);
      for (int i = 0; i < _sides; i++) {
        final double u = _sin[i];
        final double v = _cos[i];
        final double pad = v > 0 ? v : 0;
        // The flexion crease is on the inner face only. A rounded warm
        // knuckle takes its place on the back, with a finer line at the fold.
        final double bulge = joint * (.037 - .076 * pad);
        double ax = u * width * (1 + bulge);
        double az = v * width * (.91 + bulge);
        double shadow = 0;
        double pressure = 0;
        for (int j = 0; j < 3; j++) {
          final _Contact hit = j == 0 ? _outer : (j == 1 ? _inner : _opposing);
          if (hit.weight == 0) continue;
          final double toward = u * hit.nx + v * hit.nz;
          if (toward <= 0) continue;
          final double excess = ax * hit.nx + az * hit.nz - hit.limit;
          if (excess > 0) {
            pressure += excess;
            ax -= hit.nx * excess;
            az -= hit.nz * excess;
          }
          shadow += hit.weight * toward * toward;
        }
        final double along = (u * u - .4) * joint * 2;
        final double x =
            center.x + ax * across.x + az * front.x + along * dir.x;
        final double y =
            center.y + ax * across.y + az * front.y + along * dir.y;
        final double z =
            center.z + ax * across.z + az * front.z + along * dir.z;
        double nx = .91 * u * across.x + v * front.x + tip * dir.x;
        double ny = .91 * u * across.y + v * front.y + tip * dir.y;
        double nz = .91 * u * across.z + v * front.z + tip * dir.z;
        double tone =
            shade -
            joint * (5 + 13 * pad + 2 * curl) -
            shadow * 27 -
            pressure * 1.25;
        double heat = blush + joint * .68 + pressure * .11;
        if (web > 0) {
          // Ease the shading into the palm where the digit emerges.
          final double merge =
              web *
              ((97 - x.abs()) / 25).clamp(0.0, 1.0) *
              ((58 - z.abs()) / 25).clamp(0.0, 1.0);
          nx += (x * .006 - nx) * merge;
          ny += (math.max(0, y - 141) * .006 - ny) * merge;
          nz += (z * .044 - nz) * merge;
          tone += ((thumb ? -4 - 8 * curl : -3) - tone) * merge;
          heat += ((thumb ? .5 : .26) - heat) * merge;
        }
        final double length = 1 / math.sqrt(nx * nx + ny * ny + nz * nz + 1e-9);
        _point(x, y, z, nx * length, ny * length, nz * length, tone, heat);
      }
      if (!first) _join(_sides);
    }

    ring(a, one, .66, first: true, web: 1);
    ring(a + (b - a) * .23, one, thumb ? 1.26 : 1, web: 1);
    ring(
      a + (b - a) * .48,
      one,
      thumb ? 1.27 : .94,
      web: thumb ? .90 : .5,
      blush: .24,
    );
    ring(a + (b - a) * .71, one, thumb ? 1.13 : .87, web: thumb ? .51 : .1);
    // A short rounded transition over the PIP keeps the skin continuous
    // during flexion. The bones themselves still pivot at the same joint.
    final double arc = radius * .6;
    final _V corner = (two - one) * (arc * .25);
    ring(
      b - one * (arc * .72) + corner * .08,
      (one * .86 + two * .14).unit,
      .89,
      shade: 1,
      blush: .49,
    );
    ring(
      b - one * (arc * .32) + corner * .46,
      (one * .66 + two * .34).unit,
      .91,
      shade: 3,
      blush: .47,
    );
    ring(b + corner, (one + two).unit, .90, joint: 1, blush: .26);
    ring(
      b + two * (arc * .5) + corner * .25,
      (one * .25 + two * .75).unit,
      .88,
      shade: 1,
      blush: .61,
    );
    ring(b + (c - b) * .26, two, .83, shade: 1, blush: .33);
    ring(b + (c - b) * .56, two, .77);
    ring(b + (c - b) * .87, two, .77, shade: 2, blush: .54);
    ring(c, (two + three).unit, .75, joint: .87);
    ring(c + (d - c) * .13, three, .74, shade: 2, blush: .4);
    ring(c + (d - c) * .38, three, .73, blush: .53);
    ring(c + (d - c) * .64, three, .71, blush: .82);
    ring(c + (d - c) * .83, three, .64, tip: .41, blush: 1);
    ring(c + (d - c) * .95, three, .43, tip: 1.25, blush: .76);
    ring(d, three, .01, tip: 8, blush: .47);
    final _V face = axis.cross(three).unit;
    final _V edge = three.cross(face);

    void nail(
      double along,
      double arc,
      double height,
      double shade,
      double white, {
      bool first = false,
    }) {
      final _V center = c + (d - c) * along;
      for (int k = -3; k <= 3; k++) {
        final double u = arc * k / 3;
        final double v = math.sqrt(1 - u * u);
        final double width = -u * radius * height;
        final double offset = -(v * radius * height * .91 + .83);
        final _V n =
            (edge * (-u * .78) - face * v + three * (along - .6) * .26).unit;
        final double border = k.abs() == 3 ? 9 : 0;
        _point(
          center.x + edge.x * width + face.x * offset,
          center.y + edge.y * width + face.y * offset,
          center.z + edge.z * width + face.z * offset,
          n.x,
          n.y,
          n.z,
          shade - border,
          .28,
          nail: true,
          white: white,
        );
      }
      if (!first) _join(7, wrap: false);
    }

    nail(.31, .32, .72, -8, .1, first: true);
    nail(.37, .53, .72, .5, .32);
    nail(.46, .62, .72, 1, .04);
    nail(.76, .69, .67, 1, .01);
    nail(.83, .67, .63, 0, .15);
    nail(.88, .56, .54, 2, .88);
    nail(.92, .34, .47, 3, 1);
  }

  void draw(Canvas canvas) {
    int count = 0;
    for (int i = 0; i < _buckets; i++) {
      for (int f = _first[i]; f >= 0; f = _next[f]) {
        _ordered[count++] = _tris[3 * f];
        _ordered[count++] = _tris[3 * f + 1];
        _ordered[count++] = _tris[3 * f + 2];
      }
    }
    final Vertices mesh = Vertices.raw(
      VertexMode.triangles,
      Float32List.sublistView(_xy, 0, 2 * _points),
      colors: Int32List.sublistView(_color, 0, _points),
      indices: Uint16List.sublistView(_ordered, 0, count),
    );
    canvas.drawVertices(mesh, BlendMode.srcOver, _paint);
    mesh.dispose();
  }
}
