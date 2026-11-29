import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';

typedef VideoPlayerBackendInitializer = void Function();

/// Boots the video backend behind `package:media_kit`.
///
/// Android / iOS / desktop use upstream media_kit (libmpv). HarmonyOS builds
/// swap `media_kit` + `media_kit_video` for the shims in
/// `tools/harmony/stubs/` (see `tools/harmony/plugins.json` path_overrides),
/// which drive the OHOS AVPlayer through `video_player_ohos`; there
/// `MediaKit.ensureInitialized` is a no-op and this returns true.
///
/// Returns false when the native libmpv bundle is missing. Must never throw:
/// bootstrap awaits this before runApp, and an uncaught error leaves the app
/// on a white screen.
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
