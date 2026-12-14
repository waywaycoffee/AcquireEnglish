import 'package:common_learn_english/features/player/presentation/player_native_subtitles.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

void main() {
  test('keeps only selectable embedded subtitle tracks', () {
    final List<SubtitleTrack> tracks = embeddedSubtitleTracks(<SubtitleTrack>[
      SubtitleTrack.auto(),
      SubtitleTrack.no(),
      const SubtitleTrack('1', 'SDH', 'eng'),
      const SubtitleTrack('2', 'Simplified', 'chi'),
    ]);

    expect(tracks.map((SubtitleTrack track) => track.id), <String>['1', '2']);
  });

  test('uses readable labels for embedded subtitle tracks', () {
    expect(
      embeddedSubtitleTrackLabel(const SubtitleTrack('2', 'Simplified', 'chi')),
      '中文 · Simplified',
    );
  });

  test('uses distinct mobile playback profiles', () {
    final StudyPlaybackTuning android = studyPlaybackTuning(
      StudyPlaybackPlatform.android,
    );
    final StudyPlaybackTuning ios = studyPlaybackTuning(
      StudyPlaybackPlatform.ios,
    );
    final StudyPlaybackTuning harmony = studyPlaybackTuning(
      StudyPlaybackPlatform.harmony,
    );

    expect(android.networkBufferBytes, greaterThan(ios.networkBufferBytes));
    expect(ios.networkBufferBytes, greaterThan(harmony.networkBufferBytes));
    expect(android.networkReadaheadSeconds, 8);
    expect(ios.backBufferSeconds, 1);
    expect(harmony.hardwareAcceleration, isTrue);
  });

  test('android copies decoded frames into the Flutter texture', () {
    final VideoControllerConfiguration android =
        studyVideoControllerConfiguration(
          targetPlatform: TargetPlatform.android,
          operatingSystem: 'android',
        );
    final VideoControllerConfiguration ios = studyVideoControllerConfiguration(
      targetPlatform: TargetPlatform.iOS,
      operatingSystem: 'ios',
    );

    expect(android.hwdec, 'mediacodec-copy');
    expect(android.enableHardwareAcceleration, isTrue);
    expect(ios.hwdec, isNull);
  });

  test('detects Harmony independently from Android target platform', () {
    expect(
      resolveStudyPlaybackPlatform(
        targetPlatform: TargetPlatform.android,
        operatingSystem: 'ohos',
      ),
      StudyPlaybackPlatform.harmony,
    );
  });
}
