import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';
import '../../domain/mia_body.dart';
import 'mia_hand.dart';

/// Reuse a single recorded pose while the change at a joint is subpixel.
/// In a listening pause the face can continue blinking at display rate
/// without projecting thousands of finger vertices for every frame.
class MiaArmLayer {
  Picture? _picture;
  Size? _size;
  MiaBodyFrame? _body;
  bool _rightFront = true;

  // Compare the palms (rather than the wrist pivots) and give clasped hands
  // a deadband. A small change in breathing cannot invert the whole pose.
  static double _depth(MiaArm a) => a.depth + 106 * a.scale * math.sin(a.pitch);

  static bool _steady(MiaArm a, MiaArm b) =>
      (a.shoulder - b.shoulder).distanceSquared < 1.5 &&
      (a.upperDepth - b.upperDepth).abs() < 1.2 &&
      (a.depth - b.depth).abs() < 1.5 &&
      (a.drape - b.drape).abs() < .012 &&
      (a.wrist - b.wrist).distanceSquared < 1.5 &&
      (a.elbow - b.elbow).distanceSquared < 1.5 &&
      (a.scale - b.scale).abs() < .002 &&
      (a.angle - b.angle).abs() < .004 &&
      (a.roll - b.roll).abs() < .005 &&
      (a.pitch - b.pitch).abs() < .004 &&
      (a.thumb - b.thumb).abs() < .004 &&
      (a.curl - b.curl).abs() < .004 &&
      (a.index - b.index).abs() < .004 &&
      (a.spread - b.spread).abs() < .005;

  void paint(Canvas canvas, Size size, MiaBodyFrame body, Image studio) {
    final MiaBodyFrame? last = _body;
    final Picture? picture = _picture;
    final double gap = _depth(body.right) - _depth(body.left);
    final double span = (body.right.scale + body.left.scale) * .5;
    final double distance = (body.right.palm - body.left.palm).distance;
    final bool locked =
        last != null && distance < 290 * span && gap.abs() < 42 * span;
    final bool rightFront = locked ? _rightFront : gap >= 0;
    if (picture != null &&
        last != null &&
        size == _size &&
        _rightFront == rightFront &&
        _steady(body.left, last.left) &&
        _steady(body.right, last.right)) {
      canvas.drawPicture(picture);
      return;
    }
    final PictureRecorder recorder = PictureRecorder();
    _rightFront = rightFront;
    final double contact = span <= 0
        ? 0
        : ((235 - gap.abs() / span) / 160).clamp(0.0, 1.0) *
              ((450 - distance / span) / 100).clamp(0.0, 1.0);
    _paintMiaArms(Canvas(recorder), size, body, studio, rightFront, contact);
    _picture = recorder.endRecording();
    _body = body;
    _size = size;
    picture?.dispose();
    canvas.drawPicture(_picture!);
  }

  void dispose() {
    _picture?.dispose();
    _picture = null;
    _body = null;
  }
}

/// The portrait shader draws the upper arm to the elbow. The rolled cuff
/// wraps around the forearm here. Use the projected wrist as the exact
/// origin for the hand so a wrist turn can't separate either surface.
void _paintMiaArms(
  Canvas canvas,
  Size size,
  MiaBodyFrame body,
  Image studio,
  bool rightFront,
  double contact,
) {
  final double scale = math.min(size.width, size.height) / 1402;
  canvas
    ..save()
    ..clipRect(Offset.zero & size)
    ..translate(size.width * .5, size.height - 1402 * scale)
    ..scale(scale);
  final MiaArm near = rightFront ? body.right : body.left;
  final MiaArm far = rightFront ? body.left : body.right;
  final double side = rightFront ? 1 : -1;
  _arm(canvas, far, -side, studio, covering: near, contact: contact);
  _arm(canvas, near, side, studio);
  canvas.restore();
}

void _arm(
  Canvas canvas,
  MiaArm arm,
  double side,
  Image studio, {
  MiaArm? covering,
  double contact = 0,
}) {
  final Offset delta = arm.wrist - arm.elbow;
  final double distance = delta.distance;
  final Offset axis = distance < 1 ? const Offset(0, -1) : delta / distance;
  final Offset normal = Offset(-axis.dy, axis.dx);
  final Offset a = arm.elbow;
  final Offset b = arm.wrist;
  final Offset mid = (a + b) * .5;
  final double projection = (distance / 465).clamp(0.0, 1.0);
  final double radius = 70 * arm.scale;
  final double wrist = 48 * arm.scale;
  final double depth = math.sqrt(1 - projection * projection);
  // Tangent outline of the elbow, brachioradialis and tapered wrist.
  final Path outline = Path();
  Offset at(double t, double r) => a + delta * t + normal * (radius * r);
  void curve(Offset c, Offset d, Offset p) =>
      outline.cubicTo(c.dx, c.dy, d.dx, d.dy, p.dx, p.dy);
  final Offset begin = at(0, -1);
  outline.moveTo(begin.dx, begin.dy);
  curve(at(.31, -1.22), at(.74, -.71), b - normal * wrist);
  final Offset tip = axis * (wrist * (.65 + .43 * depth));
  curve(b - normal * wrist + tip, b + normal * wrist + tip, b + normal * wrist);
  curve(at(.72, .75), at(.32, 1.13), at(0, 1));
  final Offset back = axis * (radius * 1.2);
  curve(a + normal * radius - back, a - normal * radius - back, begin);
  outline.close();
  // The key light stays in studio space when the arm rotates.
  const Color edge = Color(0xffac725f);
  const Color soft = Color(0xffd29b82);
  const Color middle = Color(0xffe5b79f);
  const Color light = Color(0xfff3cab3);
  final double incidence = (normal.dx * -.68 + normal.dy * -.73 + 1) * .5;
  final Offset span = normal * (radius * 1.09);
  final Paint paint = Paint()
    ..shader = Gradient.linear(
      mid - span,
      mid + span,
      <Color>[
        Color.lerp(soft, edge, incidence)!,
        Color.lerp(light, soft, incidence)!,
        middle,
        Color.lerp(soft, light, incidence)!,
        Color.lerp(edge, soft, incidence)!,
      ],
      const <double>[0, .22, .52, .80, 1],
    );
  canvas.drawPath(outline, paint);
  // Match the palm's illumination as the wrist rolls. Fade the contact
  // shadow out with distance from the edge of the cuff.
  final double roll = arm.roll * side;
  final Offset tendon = normal * (side * math.cos(roll) * wrist * .37);
  paint.shader = Gradient.radial(
    b - axis * (distance * .15) + tendon,
    wrist * 1.55,
    const <Color>[Color(0x28fff0e2), Color(0x00fff0e2)],
  );
  canvas.drawPath(outline, paint);
  paint.shader = Gradient.linear(
    a,
    b,
    const <Color>[
      Color(0x664a2521),
      Color(0x534c2624),
      Color(0x218b4d40),
      Color(0x00e0a594),
      Color(0x05844938),
    ],
    const <double>[0, .34, .45, .58, 1],
  );
  canvas.drawPath(outline, paint);
  _forearmSurface.paint(canvas, studio, arm, axis, normal, depth, side);
  paintMiaHand(
    canvas,
    wrist: b,
    elbow: a,
    side: side,
    angle: arm.angle,
    pitch: arm.pitch,
    roll: arm.roll,
    curl: arm.curl,
    indexCurl: arm.index,
    thumbCurl: arm.thumb,
    spread: arm.spread,
    scale: arm.scale,
    covering: covering,
    contact: contact,
  );
}

/// The skin and rolled sleeve share forearm cross sections. Cache
/// their topology and angles. Vertices.raw copies the current pose before the
/// same scratch space is reused for the other arm.
class _ForearmSurface {
  _ForearmSurface() {
    int j = 0;
    for (int row = 1; row < _rows; row++) {
      for (int col = 1; col < _cols; col++) {
        final int k = row * _cols + col;
        _indices[j++] = k - _cols - 1;
        _indices[j++] = k - _cols;
        _indices[j++] = k;
        _indices[j++] = k - _cols - 1;
        _indices[j++] = k;
        _indices[j++] = k - 1;
      }
    }
  }

  static const int _rows = 13;
  static const int _segments = 14;
  static const int _cols = _segments + 1;
  static const int _count = _rows * _cols;
  static final List<double> _x = List<double>.generate(
    _cols,
    (int i) => math.sin(math.pi * (i / _segments - .5)),
  );
  static final List<double> _z = List<double>.generate(
    _cols,
    (int i) => math.cos(math.pi * (i / _segments - .5)),
  );
  final Float32List _xy = Float32List(2 * _count);
  final Float32List _uv = Float32List(2 * _count);
  final Int32List _light = Int32List(_count);
  final Uint16List _indices = Uint16List((_rows - 1) * _segments * 6);

  void paint(
    Canvas canvas,
    Image studio,
    MiaArm arm,
    Offset axis,
    Offset normal,
    double depth,
    double side,
  ) {
    final Offset elbow = arm.elbow;
    final Offset bone = arm.wrist - elbow;
    final Offset upper = elbow - arm.shoulder;
    // Dot product of both bones, including depth, distinguishes a bent
    // elbow from an arm simply reaching towards the camera.
    final double cosine =
        (upper.dx * bone.dx +
            upper.dy * bone.dy +
            arm.upperDepth * (arm.depth - arm.upperDepth)) /
        (535 * 465);
    final double flex = ((.28 - cosine) / .93).clamp(0.0, 1.0);
    final double crease = .68 * flex + .32 * arm.drape;
    final double unit = studio.width / 1122;
    // Pronation rotates a small fraction of the loose material with the wrist.
    final double twist = (arm.roll * side - 1.55) * .21;
    final double span = bone.distance * (.39 - .037 * crease) + 19;
    final double rim = -math.min(26 * depth, span * .34);
    final double incidence = normal.dx * -.64 + normal.dy * -.77;
    int k = 0;
    // Transfer the skin just below the real rolled cuff onto a tapered
    // forearm. These two UV windows stay inside the opaque skin region on
    // the 1122x1402 studio texture. Fade back to the wrist lighting where
    // the joint overlaps the hand, including for a foreshortened forearm.
    final double length = bone.distance;
    final double exposed = length - span;
    final ImageShader material = ImageShader(
      studio,
      TileMode.clamp,
      TileMode.clamp,
      _identity,
      filterQuality: FilterQuality.low,
    );
    final Paint paint = Paint()..shader = material;
    if (exposed > 16) {
      final double reach = (exposed / 95).clamp(0.0, 1.0);
      for (int j = 0; j < _rows; j++) {
        final double u = j / (_rows - 1);
        final double falloff = 1 - u * u * u;
        final double fade = reach * falloff * falloff;
        final double radius =
            (64 - 21 * u + 2 * math.sin(u * math.pi)) * arm.scale;
        final double y0 = side < 0 ? 1269 : 1278;
        final double centre = side < 0 ? 178 - 7 * u : 944 - 2 * u;
        for (int i = 0; i < _cols; i++) {
          final double x = _x[i];
          final double z = _z[i];
          final double start = span + (rim + side * x * twist * 16) * z;
          final double run = start + (length - start) * u;
          final double transverse = x * radius;
          _xy[k * 2] = elbow.dx + axis.dx * run + normal.dx * transverse;
          _xy[k * 2 + 1] = elbow.dy + axis.dy * run + normal.dy * transverse;
          _uv[k * 2] = (centre + x * 52 + twist * 15 * z * u) * unit;
          _uv[k * 2 + 1] = (y0 + (1396 - y0) * u) * unit;
          final int alpha = (fade * 156 * (2.45 * z).clamp(0.0, 1.0)).round();
          _light[k++] = (alpha << 24) | 0xfffcfa;
        }
      }
      _draw(canvas, paint);
      k = 0;
    }

    void band(
      double along,
      double radius,
      double y,
      double slope,
      double tone, {
      double gather = 0,
    }) {
      for (int i = 0; i < _cols; i++) {
        final double x = _x[i];
        final double z = _z[i];
        final double bias = side * x * twist;
        final double run =
            along + z * (slope + bias * 16 + gather * x * 10 * crease);
        final double transverse = x * (radius + gather * crease * 3);
        _xy[2 * k] = elbow.dx + axis.dx * run + normal.dx * transverse;
        _xy[2 * k + 1] = elbow.dy + axis.dy * run + normal.dy * transverse;
        _uv[2 * k] = (561 + side * 379 + 60 * x + side * twist * 38 * z) * unit;
        _uv[2 * k + 1] = (y + z * (bias * 26 + gather * crease * 8)) * unit;
        final int value =
            (tone +
                    33 * z +
                    20 * x * incidence +
                    gather * crease * (20 * z - 8 * x))
                .round()
                .clamp(0, 255);
        _light[k++] = 0xff000000 | (value * 0x10101);
      }
    }

    band(-77, 1, 988, 0, 145);
    band(-65, 50, 1007, 0, 175);
    band(-44, 70, 1024, -1, 196);
    band(-21, 80, 1050, -2, 207);
    band(0, 85, 1075, -2, 211);
    band(span * .24, 85, 1099, -3, 209, gather: .46);
    band(span * .37, 82, 1115, -4, 203, gather: -.44);
    band(span * .51, 82, 1134, -6, 222, gather: .75);
    band(span * .65, 79, 1163, rim * .44, 198, gather: -.35);
    band(span * .74, 78, 1180, rim * .63, 218, gather: .27);
    band(span * .91, 76, 1214, rim * .91, 222);
    band(span, 74, 1235, rim, 191);
    band(span + 5, 68, 1241, rim, 111);
    assert(k == _count, 'Cuff must fill every preallocated mesh row');
    _draw(canvas, paint);
    material.dispose();
  }

  void _draw(Canvas canvas, Paint paint) {
    final Vertices mesh = Vertices.raw(
      VertexMode.triangles,
      _xy,
      textureCoordinates: _uv,
      colors: _light,
      indices: _indices,
    );
    canvas.drawVertices(mesh, BlendMode.modulate, paint);
    mesh.dispose();
  }
}

final _ForearmSurface _forearmSurface = _ForearmSurface();

final Float64List _identity = Float64List.fromList(<double>[
  1,
  0,
  0,
  0,
  0,
  1,
  0,
  0,
  0,
  0,
  1,
  0,
  0,
  0,
  0,
  1,
]);
