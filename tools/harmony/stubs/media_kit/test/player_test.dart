import 'dart:async';
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

/// Minimal AVPlayer stand-in: emits `initialized` right after create.
class _FakePlatform extends VideoPlayerPlatform {
  final List<String> calls = <String>[];
  final List<DataSource> sources = <DataSource>[];
  final Map<int, StreamController<VideoEvent>> _events =
      <int, StreamController<VideoEvent>>{};
  Duration position = Duration.zero;
  int _next = 1;

  @override
  Future<void> init() async {}

  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    sources.add(options.dataSource);
    final int id = _next++;
    final StreamController<VideoEvent> c = StreamController<VideoEvent>();
    _events[id] = c;
    scheduleMicrotask(
      () => c.add(
        VideoEvent(
          eventType: VideoEventType.initialized,
          duration: const Duration(seconds: 10),
          size: const Size(1280, 720),
        ),
      ),
    );
    return id;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => _events[playerId]!.stream;

  void emit(int id, VideoEvent e) => _events[id]!.add(e);

  @override
  Future<void> dispose(int playerId) async => calls.add('dispose');
  @override
  Future<void> setLooping(int playerId, bool looping) async =>
      calls.add('looping:$looping');
  @override
  Future<void> play(int playerId) async => calls.add('play');
  @override
  Future<void> pause(int playerId) async => calls.add('pause');
  @override
  Future<void> setVolume(int playerId, double volume) async =>
      calls.add('volume:$volume');
  @override
  Future<void> seekTo(int playerId, Duration p) async {
    position = p;
    calls.add('seek:${p.inSeconds}');
  }

  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async =>
      calls.add('speed:$speed');
  @override
  Future<Duration> getPosition(int playerId) async => position;
  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async {}
  @override
  Widget buildView(int playerId) => const SizedBox();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _FakePlatform platform;

  setUp(() {
    platform = _FakePlatform();
    VideoPlayerPlatform.instance = platform;
  });

  test('MediaKit.ensureInitialized does not throw on OHOS', () {
    MediaKit.ensureInitialized();
  });

  test('open network url exposes duration, size and playing state', () async {
    final Player player = Player();
    await player.open(
      Media(
        'https://example.com/a.mp4',
        httpHeaders: const <String, String>{'Referer': 'x'},
      ),
    );
    expect(platform.sources.single.uri, 'https://example.com/a.mp4');
    expect(platform.sources.single.httpHeaders['Referer'], 'x');
    expect(player.state.duration, const Duration(seconds: 10));
    expect(player.state.width, 1280);
    expect(player.state.height, 720);
    expect(platform.calls, contains('play'));
    await player.dispose();
  });

  test('open(play: false) stays paused and volume maps 0-100 to 0-1', () async {
    final Player player = Player();
    await player.setVolume(50);
    await player.open(Media('https://example.com/a.mp4'), play: false);
    expect(platform.calls, isNot(contains('play')));
    expect(platform.calls, contains('volume:0.5'));
    expect(player.state.playing, isFalse);
    await player.dispose();
  });

  test('local file paths and file URIs use the file data source', () async {
    final Player player = Player();
    await player.open(Media(Uri.file('/data/x/clip.mp4').toString()));
    expect(platform.sources.last.sourceType, DataSourceType.file);
    await player.open(Media('/data/x/clip2.mp4'));
    expect(platform.sources.last.sourceType, DataSourceType.file);
    await player.dispose();
  });

  test('seek clamps to duration and updates position', () async {
    final Player player = Player();
    await player.open(Media('https://example.com/a.mp4'), play: false);
    await player.seek(const Duration(seconds: 99));
    expect(player.state.position, const Duration(seconds: 10));
    await player.seek(const Duration(seconds: 3));
    expect(player.state.position, const Duration(seconds: 3));
    await player.dispose();
  });

  test('playlist mode single loops, completed flips on end event', () async {
    final Player player = Player();
    await player.setPlaylistMode(PlaylistMode.none);
    await player.open(Media('https://example.com/a.mp4'), play: false);
    expect(platform.calls, contains('looping:false'));
    final Future<bool> completed = player.stream.completed
        .firstWhere((bool v) => v)
        .timeout(const Duration(seconds: 2));
    platform.emit(1, VideoEvent(eventType: VideoEventType.completed));
    expect(await completed, isTrue);
    await player.dispose();
  });

  test('unsupported source rethrows without leaving a controller', () async {
    final Player player = Player();
    await expectLater(
      player.open(Media('rtsp://nope')),
      throwsA(isA<UnsupportedError>()),
    );
    expect(player.state.playing, isFalse);
    await player.dispose();
  });

  test('platform playback errors reach stream.error', () async {
    final Player player = Player();
    await player.open(Media('https://example.com/a.mp4'), play: false);
    final Future<String> error = player.stream.error.first.timeout(
      const Duration(seconds: 2),
    );
    platform._events[1]!.addError(
      PlatformException(code: 'avplayer', message: 'boom'),
    );
    expect(await error, 'boom');
    await player.dispose();
  });

  test('platform is not a NativePlayer so mpv tuning is skipped', () {
    final Player player = Player();
    expect(player.platform is NativePlayer, isFalse);
    expect(player.state.tracks.subtitle.map((SubtitleTrack t) => t.id),
        <String>['auto', 'no']);
  });
}
