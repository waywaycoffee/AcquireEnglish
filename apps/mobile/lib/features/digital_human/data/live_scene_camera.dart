import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';

/// One camera owner. Serialize native operations: on Android a late dispose
/// of the previous lens can otherwise unbind the newly opened preview.
class LiveSceneCamera {
  CameraController? _controller;
  Future<void> _tail = Future<void>.value();
  int _request = 0;

  CameraController? get controller => _controller;
  bool get isReady => _controller?.value.isInitialized ?? false;

  Future<T> _enqueue<T>(Future<T> Function() operation) {
    final Future<T> job = _tail.then((_) => operation());
    _tail = job.then<void>((_) {}, onError: (Object _) {});
    return job;
  }

  Future<void> start({CameraLensDirection prefer = CameraLensDirection.back}) {
    final int request = ++_request;
    return _enqueue(() async {
      if (request != _request) return;
      if (isReady && _controller?.description.lensDirection == prefer) return;
      await _release();
      if (request != _request) return;
      final List<CameraDescription> cameras = await availableCameras();
      if (request != _request) return;
      final CameraDescription chosen = cameras.firstWhere(
        (CameraDescription c) => c.lensDirection == prefer,
        orElse: () => throw StateError(
          prefer == CameraLensDirection.front ? '没有可用的前置摄像头' : '没有可用的后置摄像头',
        ),
      );
      final CameraController next = CameraController(
        chosen,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );
      try {
        await next.initialize();
      } catch (_) {
        await next.dispose();
        rethrow;
      }
      if (request != _request) {
        await next.dispose();
        return;
      }
      _controller = next;
    });
  }

  /// Caller owns the temporary file and must remove it after recognition.
  Future<String?> takeStillPath() {
    final int request = _request;
    return _enqueue(() async {
      final CameraController? cam = _controller;
      if (request != _request ||
          cam == null ||
          !cam.value.isInitialized ||
          cam.value.isTakingPicture) {
        return null;
      }
      final XFile shot = await cam.takePicture();
      return shot.path;
    });
  }

  Future<void> stop() {
    _request++;
    return _enqueue(_release);
  }

  Future<void> _release() async {
    final CameraController? cam = _controller;
    _controller = null;
    if (cam == null) return;
    try {
      await cam.dispose();
    } catch (error, stack) {
      debugPrint('LiveSceneCamera dispose failed: $error\n$stack');
    }
  }
}
