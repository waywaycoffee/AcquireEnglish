import 'dart:async';
import 'dart:typed_data';
import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

class DailySelfView extends StatefulWidget {
  const DailySelfView({
    super.key,
    required this.share,
    required this.accepted,
    required this.send,
  });
  final bool share;
  final int accepted;
  final ValueChanged<Uint8List> send;
  @override
  State<DailySelfView> createState() => _View();
}

class _View extends State<DailySelfView> {
  CameraController? camera;
  bool failed = false, encoding = false;
  final clock = Stopwatch()..start();
  int next = 0;
  List<int>? previous, pending;
  @override
  void didUpdateWidget(DailySelfView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.accepted > oldWidget.accepted && pending != null) {
      previous = pending;
      pending = null;
    }
    if (!widget.share) previous = pending = null;
  }

  @override
  void initState() {
    super.initState();
    unawaited(start());
  }

  Future<void> start() async {
    try {
      final front = (await availableCameras()).firstWhere(
        (c) => c.lensDirection == CameraLensDirection.front,
      );
      if (!mounted) return;
      final c = camera = CameraController(
        front,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.yuv420,
      );
      await c.initialize();
      if (!mounted) return;
      setState(() {});
      if (widget.share) await c.startImageStream(sample);
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  Future<void> sample(CameraImage frame) async {
    if (!mounted ||
        !widget.share ||
        encoding ||
        clock.elapsedMilliseconds < next)
      return;
    next = clock.elapsedMilliseconds + 5100;
    encoding = true;
    try {
      final p = frame.planes.first;
      final signature = [
        for (int y = 1; y < 24; y++)
          for (int x = 1; x < 32; x++)
            p.bytes[(y * frame.height ~/ 24) * p.bytesPerRow +
                x * frame.width ~/ 32],
      ];
      if (pending == null && previous != null) {
        int changed = 0;
        for (int i = 0; i < signature.length; i++) {
          if ((signature[i] - previous![i]).abs() > 20) changed++;
        }
        if (changed < 24) return;
      }
      final c = camera!;
      final rotation =
          (c.description.sensorOrientation +
              (switch (c.value.deviceOrientation.name) {
                'landscapeLeft' => 90,
                'landscapeRight' => 270,
                'portraitDown' => 180,
                _ => 0,
              })) %
          360;
      final data = await compute(_encode, (frame, rotation));
      if (mounted && widget.share && data.length <= 64000) {
        widget.send(data);
        pending = signature;
      }
    } catch (_) {
      if (mounted) setState(() => failed = true);
    } finally {
      encoding = false;
    }
  }

  @override
  void dispose() {
    unawaited(camera?.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = camera;
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: ColoredBox(
        color: Colors.black87,
        child: Center(
          child: failed
              ? const Text('相机不可用', style: TextStyle(color: Colors.white))
              : c == null || !c.value.isInitialized
              ? const CircularProgressIndicator()
              : SizedBox.expand(
                  child: FittedBox(
                    fit: BoxFit.cover,
                    child: SizedBox(
                      width:
                          (MediaQuery.orientationOf(context) ==
                                  Orientation.portrait
                              ? 1 / c.value.aspectRatio
                              : c.value.aspectRatio) *
                          240,
                      height: 240,
                      child: CameraPreview(c),
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}

Uint8List _encode((CameraImage, int) input) {
  final (frame, angle) = input;
  final out = img.Image(width: frame.width ~/ 2, height: frame.height ~/ 2);
  int at(Plane p, int x, int y) =>
      p.bytes[y * p.bytesPerRow + x * (p.bytesPerPixel ?? 1)];
  for (final pixel in out) {
    final x = pixel.x, y = pixel.y;
    final l = 1.164 * (at(frame.planes[0], 2 * x, 2 * y) - 16);
    final u = at(frame.planes[1], x, y) - 128,
        v = at(frame.planes[2], x, y) - 128;
    pixel.setRgb(
      (l + 1.596 * v).clamp(0, 255),
      (l - .392 * u - .813 * v).clamp(0, 255),
      (l + 2.017 * u).clamp(0, 255),
    );
  }
  return img.encodeJpg(
    angle == 0 ? out : img.copyRotate(out, angle: angle),
    quality: 70,
  );
}
