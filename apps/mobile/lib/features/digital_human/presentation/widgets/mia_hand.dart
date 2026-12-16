import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

/// Wrist space uses the same units as the full portrait. Positive local Y
/// follows the middle finger and positive Z comes out of the palm. Mirroring
/// changes the hand, not the direction of the light or the sign of roll.
void paintMiaHand(
  Canvas canvas, {
  required Offset wrist,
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
  _hand
    // The teacher's left hand is on the viewer's right, with the
    // thumb pointing inward when she shows us the palm.
    ..orient(wrist, -side, angle, pitch, roll, scale)
    ..palm()
    ..fingers(
      curl.clamp(0.0, 1.0),
      indexCurl.clamp(0.0, 1.0),
      thumbCurl.clamp(0.0, 1.0),
      spread.clamp(0.0, 1.0),
    )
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

class _HandMesh {
  static const int _sides = 14;
  static const int _capacity = 1728;
  static const int _buckets = 384;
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

  void orient(
    Offset wrist,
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

  void _point(_V p, _V n, double tone, {bool nail = false}) {
    final int i = _points++;
    _xy[2 * i] =
        _x + _scale * (p.x * _right.x + p.y * _right.y + p.z * _right.z);
    _xy[2 * i + 1] = _y - _scale * (p.x * _up.x + p.y * _up.y + p.z * _up.z);
    _z[i] = p.x * _near.x + p.y * _near.y + p.z * _near.z + (nail ? 4.2 : 0);
    final double nx = n.x * _right.x + n.y * _right.y + n.z * _right.z;
    final double ny = n.x * _up.x + n.y * _up.y + n.z * _up.z;
    final double nz = n.x * _near.x + n.y * _near.y + n.z * _near.z;
    final double diffuse = (-.43 * nx + .45 * ny + .78 * nz).clamp(-.5, 1.0);
    final double sheen = (.93 * nz - .23 * nx + .27 * ny).clamp(0.0, 1.0);
    final double gloss = sheen * sheen * sheen * sheen;
    // Fade the carpal cap into the warm, lit forearm. Keep the more
    // directional light on the fingers so joints retain depth mid-turn.
    final double wrist = ((22 - p.y) / 44).clamp(0.0, 1.0);
    final double light =
        (diffuse * 41 + 18 * nz + 10 * gloss * gloss * gloss + tone) *
            (1 - wrist) +
        44 * wrist;
    final int r = (171 + light + (nail ? 13 : 0)).round().clamp(0, 255);
    final int g = (116 + light * 1.05 + (nail ? 7 : 0)).round().clamp(0, 255);
    final int b = (87 + light * 1.05 + (nail ? 14 : 0)).round().clamp(0, 255);
    _color[i] = 0xff000000 | (r << 16) | (g << 8) | b;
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
    final int bin = (192 + (_z[a] + _z[b] + _z[c]) * .19).floor().clamp(
      0,
      _buckets - 1,
    );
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

  void _section(
    _V p,
    _V across,
    _V front,
    double width,
    double depth,
    double tone, {
    bool first = false,
    double tip = 0,
    double cup = 0,
    bool web = false,
  }) {
    final _V axis = front.cross(across);
    for (int i = 0; i < _sides; i++) {
      final double u = _sin[i];
      final double v = _cos[i];
      final _V normal =
          (across * (u * depth / width) + front * v + axis * tip).unit;
      final _V sample =
          p + across * (u * width) + front * (v * depth + cup * u * u);
      if (web) {
        // Blend the roots into the metacarpals instead of shading five
        // disconnected tubes. A curled digit clears the web in depth.
        final double blend =
            ((194 - sample.y) / 36).clamp(0.0, 1.0) *
            ((97 - sample.x.abs()) / 30).clamp(0.0, 1.0) *
            ((52 - sample.z.abs()) / 25).clamp(0.0, 1.0);
        final _V carpal = _V(
          sample.x / 4,
          math.max(0, sample.y - 143) * .65,
          sample.z,
        ).unit;
        _point(
          sample,
          (normal * (1 - blend) + carpal * blend).unit,
          tone * (1 - blend),
        );
      } else {
        _point(sample, normal, tone);
      }
    }
    if (!first) _join(_sides);
  }

  void palm() {
    // The carpal arch flattens into a fan of knuckles. A small heel of the
    // palm extends behind the wrist pivot to cover rotation at the cuff.
    const _V across = _V(1, 0, 0);
    const _V front = _V(0, 0, 1);
    void slice(
      double y,
      double width,
      double depth, {
      double x = 0,
      double tip = 0,
      double cup = 0,
      bool first = false,
    }) {
      _section(
        _V(x, y, 0),
        across,
        front,
        width,
        depth,
        y > 148
            ? -8
            : y > 92
            ? 0
            : -3,
        tip: tip,
        cup: cup,
        first: first,
      );
    }

    slice(-23, .1, .1, tip: -6, first: true);
    slice(-15, 44, 25, tip: -.12);
    slice(0, 51, 29);
    slice(25, 58, 31);
    slice(48, 67, 34, cup: 5);
    slice(68, 73, 31, cup: 7);
    slice(92, 76, 27, cup: 10);
    slice(117, 77, 30, cup: 7);
    slice(137, 77, 29, cup: 6);
    slice(152, 71, 24, cup: 5, x: 6, tip: .18);
    slice(169, 56, 14, x: 13, tip: .5);
    slice(177, 28, 6, x: 14, tip: 1.5);
    slice(179, .1, .1, x: 14, tip: 6);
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
      _digit(root, pip, dip, dip + bone(d, .25), _V(c, -s, 0), radius, amount);
    }

    finger(55, 140, 157, 21.5, index, .25);
    finger(17, 145, 171, 21.8, curl, .033);
    finger(-21, 139, 161, 20.3, math.min(1, curl * 1.04), -.18);
    finger(-55, 122, 137, 18.3, math.min(1, curl * 1.10), -.45);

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
      bool first = false,
    }) {
      final _V front = axis.cross(dir).unit;
      _section(
        center,
        dir.cross(front),
        front,
        r * radius,
        r * radius * .90,
        shade,
        web: center.y < 205 && center.z < 65,
        tip: tip,
        first: first,
      );
    }

    ring(a, one, .62, first: true);
    ring(a + (b - a) * .26, one, thumb ? 1.41 : 1, shade: -6);
    ring(a + (b - a) * .5, one, thumb ? 1.42 : .94, shade: 1);
    ring(a + (b - a) * .80, one, thumb ? 1.12 : .87);
    ring(a + (b - a) * .92, one, .93, shade: 4);
    ring(b, (one + two).unit, .92, shade: -15 - 5 * curl);
    ring(b + (c - b) * .13, two, .88, shade: 2);
    ring(b + (c - b) * .47, two, .79, shade: 2);
    ring(b + (c - b) * .78, two, .77);
    ring(c, (two + three).unit, .79, shade: -13 - 3 * curl);
    ring(c + (d - c) * .16, three, .74, shade: 2);
    ring(c + (d - c) * .59, three, .72);
    ring(c + (d - c) * .82, three, .65, tip: .45);
    ring(c + (d - c) * .95, three, .43, tip: 1.25);
    ring(d, three, .01, tip: 8);
    final _V face = axis.cross(three).unit;
    final _V edge = three.cross(face);
    void nail(double along, double arc, double height, {bool first = false}) {
      for (int k = -2; k <= 2; k++) {
        final double u = arc * k / 2;
        final double v = math.sqrt(1 - u * u);
        final _V n = edge * (-u) - face * v;
        _point(
          c +
              (d - c) * along +
              edge * (-u * radius * height) -
              face * (v * radius * height * .91 + 1.1),
          n,
          1,
          nail: true,
        );
      }
      if (!first) _join(5, wrap: false);
    }

    nail(.32, .31, .72, first: true);
    nail(.40, .62, .72);
    nail(.73, .64, .70);
    nail(.87, .49, .58);
    nail(.90, .23, .54);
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
