// Harmony-only shim of media_kit_video (Video / VideoController).
//
// The media_kit shim Player owns a `video_player` controller backed by the OHOS
// AVPlayer; [Video] paints its texture inside a letterboxed black canvas.
library media_kit_video;

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:video_player/video_player.dart';

class VideoControllerConfiguration {
  const VideoControllerConfiguration({
    this.vo,
    this.hwdec,
    this.scale = 1.0,
    this.width,
    this.height,
    this.enableHardwareAcceleration = true,
  });

  final String? vo;
  final String? hwdec;
  final double scale;
  final int? width;
  final int? height;
  final bool enableHardwareAcceleration;
}

class VideoController {
  VideoController(
    this.player, {
    this.configuration = const VideoControllerConfiguration(),
  });

  final Player player;
  final VideoControllerConfiguration configuration;

  /// Completes once the AVPlayer reports a decoded video size.
  Future<void> waitUntilFirstFrameRendered() async {
    if ((player.state.width ?? 0) > 0) return;
    await player.stream.width.firstWhere((int? w) => (w ?? 0) > 0);
  }
}

class SubtitleViewConfiguration {
  const SubtitleViewConfiguration({
    this.visible = true,
    this.style = const TextStyle(
      height: 1.4,
      fontSize: 32.0,
      color: Color(0xffffffff),
      backgroundColor: Color(0xaa000000),
    ),
    this.textAlign = TextAlign.center,
    this.textScaler,
    this.padding = const EdgeInsets.fromLTRB(16.0, 0.0, 16.0, 24.0),
  });

  final bool visible;
  final TextStyle style;
  final TextAlign textAlign;
  final TextScaler? textScaler;
  final EdgeInsets padding;
}

typedef VideoControlsBuilder = Widget Function(Object state);

class Video extends StatelessWidget {
  const Video({
    super.key,
    required this.controller,
    this.width,
    this.height,
    this.fit = BoxFit.contain,
    this.fill = const Color(0xFF000000),
    this.alignment = Alignment.center,
    this.aspectRatio,
    this.filterQuality = FilterQuality.low,
    this.controls,
    this.subtitleViewConfiguration = const SubtitleViewConfiguration(),
    this.pauseUponEnteringBackgroundMode = true,
    this.resumeUponEnteringForegroundMode = false,
    this.wakelock = true,
  });

  final VideoController controller;
  final double? width;
  final double? height;
  final BoxFit fit;
  final Color fill;
  final AlignmentGeometry alignment;
  final double? aspectRatio;
  final FilterQuality filterQuality;
  final VideoControlsBuilder? controls;
  final SubtitleViewConfiguration subtitleViewConfiguration;
  final bool pauseUponEnteringBackgroundMode;
  final bool resumeUponEnteringForegroundMode;
  final bool wakelock;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: height,
      child: ColoredBox(
        color: fill,
        child: ValueListenableBuilder<VideoPlayerController?>(
          valueListenable: controller.player.videoPlayerController,
          builder: (BuildContext context, VideoPlayerController? vp, _) {
            if (vp == null) return const SizedBox.expand();
            return ListenableBuilder(
              listenable: vp,
              builder: (BuildContext context, _) {
                final VideoPlayerValue value = vp.value;
                if (!value.isInitialized) return const SizedBox.expand();
                final double ratio = aspectRatio ?? value.aspectRatio;
                return FittedBox(
                  fit: fit,
                  alignment: alignment,
                  clipBehavior: Clip.hardEdge,
                  child: SizedBox(
                    width: 1000.0 * ratio,
                    height: 1000.0,
                    child: VideoPlayer(vp),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}
