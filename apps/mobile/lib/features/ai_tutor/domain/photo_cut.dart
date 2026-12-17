import 'dart:isolate';
import 'dart:io';
import 'dart:typed_data';
import 'package:image/image.dart' as im;

typedef PhotoCut = ({
  Uint8List piece,
  Uint8List changed,
  int w,
  int h,
  Uint8List mask,
});

extension CutHit on PhotoCut {
  bool contains(double x, double y) =>
      x >= 0 &&
      y >= 0 &&
      x < 1 &&
      y < 1 &&
      mask[(y * h).floor() * w + (x * w).floor()] == 2;
}

im.Image _decode(String path) {
  final source = im.decodeImage(File(path).readAsBytesSync());
  if (source == null) throw const FormatException('无法读取照片');
  final oriented = im.bakeOrientation(source);
  return oriented.width <= 720 && oriented.height <= 720
      ? oriented
      : im.copyResize(
          oriented,
          width: oriented.width >= oriented.height ? 720 : null,
          height: oriented.height > oriented.width ? 720 : null,
        );
}

Uint8List photoPreview(String path) => im.encodeJpg(_decode(path), quality: 82);

// Keep the worker closure outside the widget so it cannot capture State,
// a RenderBox, or any other native Flutter object through a shared context.
Future<PhotoCut?> segmentPhoto(
  String path,
  double x,
  double y,
  int tolerance,
) => Isolate.run(() => cutPhoto(path, x, y, tolerance));

// Seeded connected component in RGB space. Reject tiny or background-sized
// regions instead of presenting the entire image as a successful cutout.
PhotoCut? cutPhoto(String path, double x, double y, int tolerance) {
  final src = _decode(path);
  final w = src.width, h = src.height;
  final seed =
      (y * h).floor().clamp(0, h - 1) * w + (x * w).floor().clamp(0, w - 1);
  final initial = src.getPixel(seed % w, seed ~/ w);
  final queue = <int>[seed];
  final seen = Uint8List(w * h)..[seed] = 1;
  int left = w, right = 0, top = h, bottom = 0;
  void add(int idx) {
    if (seen[idx] != 0) return;
    seen[idx] = 1;
    final p = src.getPixel(idx % w, idx ~/ w);
    final r = p.r - initial.r, g = p.g - initial.g, b = p.b - initial.b;
    if (r * r + g * g + b * b <= tolerance * tolerance) queue.add(idx);
  }

  for (var i = 0; i < queue.length; i++) {
    if (queue.length > w * h * .52) return null;
    final idx = queue[i], a = idx % w, b = idx ~/ w;
    if (a < left) left = a;
    if (a > right) right = a;
    if (b < top) top = b;
    if (b > bottom) bottom = b;
    if (a > 0) add(idx - 1);
    if (a < w - 1) add(idx + 1);
    if (b > 0) add(idx - w);
    if (b < h - 1) add(idx + w);
  }
  if (queue.length < 48 || right - left < 5 || bottom - top < 5) return null;
  final piece = im.Image(
    width: right - left + 1,
    height: bottom - top + 1,
    numChannels: 4,
  );
  for (final idx in queue) {
    seen[idx] = 2;
    final a = idx % w, b = idx ~/ w;
    final p = src.getPixel(a, b);
    piece.setPixelRgba(a - left, b - top, p.r, p.g, p.b, 255);
    src.setPixelRgb(
      a,
      b,
      p.r > 127 ? p.r - 115 : p.r + 115,
      p.g > 127 ? p.g - 115 : p.g + 115,
      p.b > 127 ? p.b - 115 : p.b + 115,
    );
  }
  return (
    piece: im.encodePng(piece),
    changed: im.encodePng(src),
    w: w,
    h: h,
    mask: seen,
  );
}
