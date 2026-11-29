import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';

typedef VideoPlayerBackendInitializer = void Function();

/// Returns false when the native libmpv bundle is missing (e.g. HarmonyOS).
/// Must never throw: bootstrap awaits this before runApp, and an uncaught
/// error leaves the app on a white screen.
bool initializeVideoPlayerBackend({
  VideoPlayerBackendInitializer ensureInitialized = MediaKit.ensureInitialized,
}) {
  try {
    ensureInitialized();
    return true;
  } catch (error, stack) {
    debugPrint('media_kit init skipped: $error\n$stack');
    return false;
  }
}
