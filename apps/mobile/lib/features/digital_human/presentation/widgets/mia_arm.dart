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

  static bool _steady(MiaArm a, MiaArm b) =>
      (a.wrist - b.wrist).distanceSquared < 1.5 &&
      (a.elbow - b.elbow).distanceSquared < 1.5 &&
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
    if (picture != null &&
        last != null &&
        size == _size &&
        _steady(body.left, last.left) &&
        _steady(body.right, last.right)) {
      canvas.drawPicture(picture);
      return;
    }
    final PictureRecorder recorder = PictureRecorder();
    _paintMiaArms(Canvas(recorder), size, body, studio);
    _picture = recorder.endRecording();
    _body = body;
    _size = size;
    picture?.dispose();
    canvas.drawPicture(_picture!);
  }

  void dispose() {
    _picture?.dispose();
    _picture = null;
  }
}

/// The shirt cuff is carried by the upper-arm bone in the portrait shader.
/// The forearm starts inside its rim; use the projected wrist as the exact
/// origin for the hand so a wrist turn can't separate either surface.
void _paintMiaArms(Canvas canvas, Size size, MiaBodyFrame body, Image studio) {
  final double scale = math.min(size.width, size.height) / 1402;
  canvas
    ..save()
    ..clipRect(Offset.zero & size)
    ..translate(size.width * .5, size.height - 1402 * scale)
    ..scale(scale);
  if (body.left.depth < body.right.depth) {
    _arm(canvas, body.left, -1, studio);
    _arm(canvas, body.right, 1, studio);
  } else {
    _arm(canvas, body.right, 1, studio);
    _arm(canvas, body.left, -1, studio);
  }
  canvas.restore();
}

void _arm(Canvas canvas, MiaArm arm, double side, Image studio) {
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
  final Paint shadow = Paint()
    ..color = const Color(0x350f1421)
    ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12);
  canvas.drawPath(outline.shift(const Offset(5, 12)), shadow);
  // The key light stays in studio space when the arm rotates.
  const Color edge = Color(0xffa66e54);
  const Color soft = Color(0xffd39a7a);
  const Color middle = Color(0xffe0ac8b);
  const Color light = Color(0xffedbd9d);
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
  paint.shader = Gradient.linear(
    a - axis * radius,
    b,
    const <Color>[
      Color(0x76492112),
      Color(0x0a70372a),
      Color(0x00db9b81),
      Color(0x1b8d4229),
    ],
    const <double>[0, .27, .72, 1],
  );
  canvas.drawPath(outline, paint);
  _rolledSleeve(canvas, studio, a, delta, axis, normal, depth, side);
  paintMiaHand(
    canvas,
    wrist: b,
    side: side,
    angle: arm.angle,
    pitch: arm.pitch,
    roll: arm.roll,
    curl: arm.curl,
    indexCurl: arm.index,
    thumbCurl: arm.thumb,
    spread: arm.spread,
    scale: arm.scale,
  );
}

/// Rolled fabric uses the same photograph as the shoulder. Wrap its folds
/// around the elbow cap and the first third of the forearm. The near edge
/// of the cuff lifts as the wrist points out of the screen.
void _rolledSleeve(
  Canvas canvas,
  Image studio,
  Offset elbow,
  Offset bone,
  Offset axis,
  Offset normal,
  double depth,
  double side,
) {
  final double unit = studio.width / 1122;
  const int steps = 10;
  final List<Offset> points = <Offset>[];
  final List<Offset> uv = <Offset>[];
  final List<Color> light = <Color>[];
  final List<int> indices = <int>[];
  final double span = bone.distance * .39 + 19;
  void band(double along, double radius, double y, double slope, int tone) {
    for (int i = 0; i <= steps; i++) {
      final double theta = math.pi * (i / steps - .5);
      final double x = math.sin(theta);
      final double z = math.cos(theta);
      final int k = points.length;
      points.add(elbow + axis * (along + slope * z) + normal * (x * radius));
      uv.add(Offset((561 + side * 379 + x * 62) * unit, y * unit));
      final int value = (tone + 34 * z - 12 * x * normal.dx).round().clamp(
        0,
        255,
      );
      light.add(Color.fromARGB(255, value, value, value));
      if (k > steps && i > 0) {
        indices.addAll(<int>[
          k - steps - 2,
          k - steps - 1,
          k,
          k - steps - 2,
          k,
          k - 1,
        ]);
      }
    }
  }

  band(-77, 1, 988, 0, 127);
  band(-63, 53, 1009, 0, 164);
  band(-37, 76, 1028, -2, 195);
  band(0, 86, 1075, -2, 205);
  band(span * .4, 85, 1110, -8, 218);
  band(span * .65, 79, 1166, -10, 225);
  band(span * .91, 76, 1214, -20 * depth, 222);
  band(span, 74, 1235, -26 * depth, 193);
  band(span + 4, 69, 1241, -26 * depth, 111);
  final Vertices mesh = Vertices(
    VertexMode.triangles,
    points,
    textureCoordinates: uv,
    colors: light,
    indices: indices,
  );
  final ImageShader material = ImageShader(
    studio,
    TileMode.clamp,
    TileMode.clamp,
    _identity,
    filterQuality: FilterQuality.low,
  );
  canvas.drawVertices(mesh, BlendMode.modulate, Paint()..shader = material);
  mesh.dispose();
  material.dispose();
}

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
