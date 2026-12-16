import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

const int _grid = 24;
const int _count = _grid * _grid;
const int _block = 4;
const int _side = _grid * _block;

/// A transient 2.25 KiB grid of local luminance, two opponent colours and
/// edge contrast. No file handle, JPEG or decoded image survives a sample.
final class SceneSignature {
  const SceneSignature._(
    this._cells,
    this._luma,
    this._co,
    this._cg,
    this._contrast,
  );

  final Uint8List _cells;
  final double _luma;
  final double _co;
  final double _cg;
  final double _contrast;
}

/// Decode asynchronously in the engine, then reduce only a 96×96 thumbnail
/// in Dart. The caller owns the file and decides when to accept a new baseline.
Future<SceneSignature?> sceneSignature(String jpegPath) async {
  ui.ImmutableBuffer? buffer;
  ui.ImageDescriptor? descriptor;
  ui.Codec? codec;
  ui.Image? image;
  try {
    buffer = await ui.ImmutableBuffer.fromFilePath(jpegPath);
    descriptor = await ui.ImageDescriptor.encoded(buffer);
    codec = await descriptor.instantiateCodec(
      targetWidth: _side,
      targetHeight: _side,
    );
    image = (await codec.getNextFrame()).image;
    final ByteData? data = await image.toByteData();
    if (data == null || image.width != _side || image.height != _side) {
      return null;
    }
    return _summarize(Uint8List.sublistView(data));
  } on Exception {
    // The camera may have stopped or removed an incomplete capture.
    return null;
  } finally {
    image?.dispose();
    codec?.dispose();
    descriptor?.dispose();
    buffer?.dispose();
  }
}

SceneSignature _summarize(Uint8List rgba) {
  final Uint8List cells = Uint8List(_count * 4);
  int sumY = 0;
  int sumY2 = 0;
  int sumCo = 0;
  int sumCg = 0;

  void edge(int i, int j) {
    final int contrast =
        ((cells[i] - cells[j]).abs() +
                (cells[i + 1] - cells[j + 1]).abs() +
                (cells[i + 2] - cells[j + 2]).abs())
            .clamp(0, 255);
    cells[i + 3] = math.max(cells[i + 3], contrast);
    cells[j + 3] = math.max(cells[j + 3], contrast);
  }

  for (int y = 0; y < _grid; y++) {
    for (int x = 0; x < _grid; x++) {
      int r = 0;
      int g = 0;
      int b = 0;
      for (int row = 0; row < _block; row++) {
        int p = ((y * _block + row) * _side + x * _block) * 4;
        for (int col = 0; col < _block; col++, p += 4) {
          r += rgba[p];
          g += rgba[p + 1];
          b += rgba[p + 2];
        }
      }
      // YCoCg distinguishes objects of equal brightness but different colour.
      const int n = _block * _block;
      final int i = (y * _grid + x) * 4;
      final int luma = (r + 2 * g + b) ~/ (4 * n);
      cells[i] = luma;
      cells[i + 1] = 128 + (r - b) ~/ (2 * n);
      cells[i + 2] = 128 + (2 * g - r - b) ~/ (4 * n);
      sumY += luma;
      sumY2 += luma * luma;
      sumCo += cells[i + 1];
      sumCg += cells[i + 2];
      if (x > 0) edge(i, i - 4);
      if (y > 0) edge(i, i - 4 * _grid);
    }
  }
  final double mean = sumY / _count;
  // A small floor prevents unstable exposure gain on blank walls.
  return SceneSignature._(
    cells,
    mean,
    sumCo / _count,
    sumCg / _count,
    math.sqrt(400 + sumY2 / _count - mean * mean),
  );
}

/// Compare with the last *accepted* observation, not the last camera tick.
/// Slow changes must accumulate while recognition is skipped or retried.
bool sceneChanged(SceneSignature? previous, SceneSignature next) {
  if (previous == null) return true;
  final Uint8List a = previous._cells;
  final Uint8List b = next._cells;
  final double gain = (next._contrast / previous._contrast).clamp(.75, 1.33);
  final double light = (next._luma - previous._luma).clamp(-64.0, 64.0);
  final double co = (next._co - previous._co).clamp(-12.0, 12.0);
  final double cg = (next._cg - previous._cg).clamp(-12.0, 12.0);
  int changed = 0;
  final Uint8List strong = Uint8List(_count);
  for (int k = 0; k < _count; k++) {
    final int i = 4 * k;
    final double expected =
        (a[i] - previous._luma) * gain + previous._luma + light;
    // Allow sub-cell camera motion at high-contrast edges, in either direction.
    final double delta =
        (b[i] - expected).abs() +
        (b[i + 1] - a[i + 1] - co).abs() +
        (b[i + 2] - a[i + 2] - cg).abs() -
        .30 * (a[i + 3] + b[i + 3]);
    if (delta > 22 && ++changed >= _count * .06) return true;
    if (delta > 36) strong[k] = 1;
    // A small item can occupy under 1% of the view. Require three neighbours
    // in a 2×2 block rather than triggering on isolated JPEG artifacts.
    if (k >= _grid &&
        k % _grid != 0 &&
        strong[k] + strong[k - 1] + strong[k - _grid] + strong[k - _grid - 1] >=
            3) {
      return true;
    }
  }
  return false;
}
