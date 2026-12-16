import 'dart:async';
import 'dart:io';

import '../domain/scene_change_gate.dart';

/// The preview runs at camera speed. Only this sampler takes stills.
/// A slow inference drops ticks, never queues frames or uploads the JPEG.
class LiveSceneSampler {
  LiveSceneSampler({
    required this.capture,
    required this.describe,
    required this.publish,
  });

  final Future<String?> Function() capture;
  final Future<String> Function(String path) describe;
  final Future<void> Function(String text) publish;
  Timer? _timer;
  SceneSignature? _baseline;
  String? _lastDescription;
  bool _processing = false;
  bool _closed = false;

  void start() {
    if (_closed || _timer != null) return;
    _timer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => unawaited(_sample()),
    );
    unawaited(_sample());
  }

  void stop() {
    _closed = true;
    _timer?.cancel();
    _baseline = null;
    _lastDescription = null;
  }

  Future<void> _sample() async {
    if (_closed || _processing) return;
    _processing = true;
    String? path;
    try {
      path = await capture();
      if (_closed || path == null) return;
      final SceneSignature? next = await sceneSignature(path);
      if (_closed || next == null || !sceneChanged(_baseline, next)) return;
      final String description = await describe(path);
      await _remove(path);
      path = null;
      if (_closed) return;
      if (_lastDescription != description) await publish(description);
      if (_closed) return;
      // A failed request must not prevent an identical frame retrying.
      _baseline = next;
      _lastDescription = description;
    } on Exception {
      // Temporary camera, ML or transport failures retry on the next tick.
    } finally {
      if (path != null) await _remove(path);
      _processing = false;
    }
  }

  static Future<void> _remove(String path) async {
    try {
      await File(path).delete();
    } on FileSystemException {
      // The camera plugin or OS may already have removed this cache file.
    }
  }
}
