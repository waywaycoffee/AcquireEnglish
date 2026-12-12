import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

/// Study player never paints softsubs on the video surface — hardsubs stay
/// readable and learners use the list under the player instead.
const SubtitleViewConfiguration kHiddenSubtitleViewConfiguration =
    SubtitleViewConfiguration(
      visible: false,
      style: TextStyle(fontSize: 1, color: Color(0x00000000)),
    );

List<SubtitleTrack> embeddedSubtitleTracks(Iterable<SubtitleTrack> tracks) {
  return tracks
      .where((SubtitleTrack track) => track.id != 'auto' && track.id != 'no')
      .toList(growable: false);
}

String embeddedSubtitleTrackLabel(SubtitleTrack track) {
  final String language = switch (track.language) {
    'eng' || 'en' => '英语',
    'chi' || 'zho' || 'zh' => '中文',
    final String value when value.trim().isNotEmpty => value,
    _ => '未知语言',
  };
  final String? title = track.title?.trim();
  return title == null || title.isEmpty ? language : '$language · $title';
}

/// Disable Flutter + native (libass/mpv) soft-subtitle painting.
///
/// Call after [Player.open] and whenever tracks refresh — mpv may auto-select
/// a default soft track (`subs-fallback`) that would cover burned-in hardsubs.
Future<void> suppressPlayerSoftSubtitles(Player player) async {
  try {
    await player.setSubtitleTrack(SubtitleTrack.no());
  } catch (_) {}
  final PlatformPlayer? platform = player.platform;
  if (platform is! NativePlayer) {
    return;
  }
  const List<(String, String)> props = <(String, String)>[
    ('sid', 'no'),
    ('secondary-sid', 'no'),
    ('sub-visibility', 'no'),
    ('secondary-sub-visibility', 'no'),
    ('sub-ass', 'no'),
    ('subs-fallback', 'no'),
    ('subs-with-matching-audio', 'no'),
  ];
  for (final (String name, String value) in props) {
    try {
      await platform.setProperty(name, value);
    } catch (_) {}
  }
}

enum StudyPlaybackPlatform { android, ios, harmony, desktop }

class StudyPlaybackTuning {
  const StudyPlaybackTuning({
    required this.localBufferBytes,
    required this.networkBufferBytes,
    required this.networkReadaheadSeconds,
    required this.backBufferSeconds,
    required this.hardwareAcceleration,
  });

  final int localBufferBytes;
  final int networkBufferBytes;
  final int networkReadaheadSeconds;
  final int backBufferSeconds;
  final bool hardwareAcceleration;

  int bufferBytes({required bool network}) =>
      network ? networkBufferBytes : localBufferBytes;
}

StudyPlaybackPlatform resolveStudyPlaybackPlatform({
  TargetPlatform? targetPlatform,
  String? operatingSystem,
}) {
  final String os = (operatingSystem ?? Platform.operatingSystem).toLowerCase();
  if (os == 'ohos' || os == 'harmonyos') {
    return StudyPlaybackPlatform.harmony;
  }
  switch (targetPlatform ?? defaultTargetPlatform) {
    case TargetPlatform.android:
      return StudyPlaybackPlatform.android;
    case TargetPlatform.iOS:
      return StudyPlaybackPlatform.ios;
    default:
      return StudyPlaybackPlatform.desktop;
  }
}

StudyPlaybackTuning studyPlaybackTuning(StudyPlaybackPlatform platform) {
  const int mb = 1024 * 1024;
  return switch (platform) {
    StudyPlaybackPlatform.android => const StudyPlaybackTuning(
      localBufferBytes: 24 * mb,
      // HTTPS OSS playback on mobile networks: a deeper demuxer window keeps
      // short stalls (cell handover, Wi-Fi roam) from reaching the surface.
      networkBufferBytes: 64 * mb,
      networkReadaheadSeconds: 8,
      backBufferSeconds: 2,
      hardwareAcceleration: true,
    ),
    StudyPlaybackPlatform.ios => const StudyPlaybackTuning(
      localBufferBytes: 16 * mb,
      networkBufferBytes: 32 * mb,
      networkReadaheadSeconds: 4,
      backBufferSeconds: 1,
      hardwareAcceleration: true,
    ),
    StudyPlaybackPlatform.harmony => const StudyPlaybackTuning(
      localBufferBytes: 12 * mb,
      networkBufferBytes: 24 * mb,
      networkReadaheadSeconds: 3,
      backBufferSeconds: 1,
      hardwareAcceleration: true,
    ),
    StudyPlaybackPlatform.desktop => const StudyPlaybackTuning(
      localBufferBytes: 24 * mb,
      networkBufferBytes: 32 * mb,
      networkReadaheadSeconds: 5,
      backBufferSeconds: 2,
      hardwareAcceleration: false,
    ),
  };
}

/// Apply seek/cache behavior after [Player.open]. Unsupported native
/// properties are ignored so older devices still play instead of failing.
Future<void> applyStudyPlaybackTuning(
  Player player, {
  required bool network,
  StudyPlaybackPlatform? platform,
}) async {
  final PlatformPlayer? playerPlatform = player.platform;
  if (playerPlatform is! NativePlayer) return;
  final StudyPlaybackTuning tuning = studyPlaybackTuning(
    platform ?? resolveStudyPlaybackPlatform(),
  );
  final List<(String, String)> properties = <(String, String)>[
    ('hr-seek', 'yes'),
    ('video-sync', 'audio'),
    if (network) ...<(String, String)>[
      ('cache', 'yes'),
      ('demuxer-readahead-secs', '${tuning.networkReadaheadSeconds}'),
      ('cache-secs', '${tuning.networkReadaheadSeconds}'),
      // OSS playback is plain HTTPS: survive a dropped range request instead
      // of freezing the video, and do not give up on a slow first byte.
      ('http-reconnect', 'yes'),
      ('network-timeout', '45'),
      ('cache-pause-wait', '1'),
    ],
  ];
  for (final (String name, String value) in properties) {
    try {
      await playerPlatform.setProperty(name, value);
    } catch (_) {}
  }
}

/// Shared [Player] factory for study screens — libass off from the start.
///
/// [largeNetworkBuffer] helps Baidu/OpenList MKV progressive streams where
/// audio often starts before the first video keyframe arrives.
Player createStudyVideoPlayer({
  bool largeNetworkBuffer = false,
  StudyPlaybackPlatform? platform,
}) {
  final StudyPlaybackTuning tuning = studyPlaybackTuning(
    platform ?? resolveStudyPlaybackPlatform(),
  );
  return Player(
    configuration: PlayerConfiguration(
      // Cap demuxer cache: 2h+ MKV (e.g. Harry Potter) + 96MB buffer OOM'd
      // mid-film. Netdisk/B站 still get a larger progressive window than local.
      bufferSize: tuning.bufferBytes(network: largeNetworkBuffer),
    ),
  );
}

/// Android `hwdec=auto-safe` picks mediacodec, which draws onto a Surface
/// Flutter never composites. OSS/HEVC then plays audio over a white texture.
/// `mediacodec-copy` copies frames into the `vo=gpu` texture the widget shows.
VideoControllerConfiguration studyVideoControllerConfiguration({
  TargetPlatform? targetPlatform,
  String? operatingSystem,
}) {
  final StudyPlaybackPlatform platform = resolveStudyPlaybackPlatform(
    targetPlatform: targetPlatform,
    operatingSystem: operatingSystem,
  );
  final TargetPlatform target = targetPlatform ?? defaultTargetPlatform;
  return VideoControllerConfiguration(
    enableHardwareAcceleration: target != TargetPlatform.macOS,
    hwdec: platform == StudyPlaybackPlatform.android ? 'mediacodec-copy' : null,
  );
}
