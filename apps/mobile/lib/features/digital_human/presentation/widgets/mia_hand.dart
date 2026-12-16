import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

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
}) {
  if (scale <= 0) return;
  final double grip = curl.clamp(0.0, 1.0);
  final double pointer = indexCurl.clamp(0.0, 1.0);
  final double thumb = thumbCurl.clamp(0.0, 1.0);
  _hand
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

typedef _PalmVertex = ({
  _V p,
  _V n,
  double tone,
  double blush,
  double pressure,
  double pad,
});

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

  void fingers(double curl, double index, double thumb, double spread) {
    // Metacarpal, proximal and distal joint angles are coupled but not
    // identical. The fan narrows when closing around an imaginary object.
    void finger(
      double x,
      double y,
      double length,
      double radius,
      double amount,
      double fan,
    ) {
      final double a = fan * (.16 + .84 * spread) * (1 - amount);
      final double s = math.sin(a);
      final double c = math.cos(a);
      final double m = 1.29 * amount;
      final double p = m + 1.70 * amount;
      final double d = p + .99 * amount;
      _V bone(double theta, double ratio) =>
          _V(s * math.cos(theta), c * math.cos(theta), math.sin(theta)) *
          (length * ratio);
      final _V root = _V(x, y, 5 + 8 * amount);
      final _V pip = root + bone(m, .46);
      final _V dip = pip + bone(p, .29);
      _digit(
        root,
        pip,
        dip,
        dip + bone(d, .25),
        _V(c, -s, 0),
        radius,
        amount,
        occlusion: 1 - spread * (1 - amount),
        outerEdge: x > 40
            ? 1
            : x < -40
            ? -1
            : 0,
      );
    }

    finger(55, 140, 157, 20.4, index, .25);
    finger(17, 145, 171, 21.1, curl, .033);
    finger(-21, 139, 161, 19.8, math.min(1, curl * 1.04), -.18);
    finger(-55, 122, 137, 17.2, math.min(1, curl * 1.10), -.45);

    // The thumb swings about its basal saddle and crosses the folded fingers.
    final double reach = spread * (1 - thumb);
    // In a thumbs-up the opposed thumb clears the curled index and
    // extends along the radial edge of the fist.
    final double raised = reach * index * curl;
    const _V base = _V(24, 18, 2);
    final _V knuckle = _V(
      72 + 11 * reach - 8 * thumb + raised * 6,
      82 - 8 * reach,
      17 + 45 * thumb,
    );
    final _V joint = _V(
      87 + 28 * reach - 48 * thumb + 36 * raised,
      132 - 26 * reach - 12 * thumb - 29 * raised,
      26 + 86 * thumb,
    );
    final _V end = _V(
      90 + 46 * reach - 100 * thumb + 65 * raised,
      179 - 35 * reach - 36 * thumb - 64 * raised,
      31 + 81 * thumb,
    );
    _digit(
      base,
      knuckle,
      joint,
      end,
      _V(.8 - 1.65 * thumb, -.55, .3 * thumb).unit,
      24,
      thumb,
      thumb: true,
    );
  }

  void _digit(
    _V a,
    _V b,
    _V c,
    _V d,
    _V axis,
    double radius,
    double curl, {
    bool thumb = false,
    double occlusion = 0,
    double outerEdge = 0,
  }) {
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
      final double contact = occlusion * (1 - tip).clamp(0.0, 1.0);
      for (int i = 0; i < _sides; i++) {
        final double u = _sin[i];
        final double v = _cos[i];
        final double pad = v > 0 ? v : 0;
        // The flexion crease is on the inner face only. A rounded warm
        // knuckle takes its place on the back, with a finer line at the fold.
        final double bulge = joint * (.037 - .076 * pad);
        final double ax = u * width * (1 + bulge);
        final double az = v * width * (.91 + bulge);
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
        final double between = u * outerEdge > 0 ? 0 : u * u;
        double tone =
            shade - joint * (5 + 13 * pad + 2 * curl) - contact * between * 17;
        double heat = blush + joint * .68;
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
    ring(a + (b - a) * .88, one, .89, shade: 1, blush: .49);
    ring(a + (b - a) * .95, one, .91, shade: 3, blush: .47);
    ring(b, (one + two).unit, .90, joint: 1, blush: .26);
    ring(b + (c - b) * .12, two, .88, shade: 1, blush: .61);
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
