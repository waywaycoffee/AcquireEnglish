// Harmony-only shim of the media_kit API subset AcquireEnglish uses.
//
// Upstream media_kit is built on libmpv, which has no OHOS build:
// `MediaKit.ensureInitialized()` throws "Unsupported operating system: ohos".
// This package keeps the same public surface (Player / Media / PlayerState /
// PlayerStream / tracks) but drives the OHOS AVPlayer through the official
// `video_player` plugin (`video_player_ohos`). Shared app code therefore keeps
// importing `package:media_kit/media_kit.dart` on every platform; only the
// Harmony pubspec swaps in this implementation (see tools/harmony/plugins.json).
//
// Known gaps vs. libmpv: no embedded soft-subtitle tracks, no mpv properties
// (`platform` is null), no screenshot, no ABR/track switching.
library media_kit;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:flutter/foundation.dart';
import 'package:video_player/video_player.dart';

/// No-op: AVPlayer needs no native bootstrap.
class MediaKit {
  const MediaKit._();
  static void ensureInitialized({String? libmpv, bool logLevel = false}) {}
}

abstract class Playable {
  const Playable();
}

class Media extends Playable {
  Media(
    this.uri, {
    this.extras,
    this.httpHeaders,
    this.start,
    this.end,
  });

  final String uri;
  final Map<String, dynamic>? extras;
  final Map<String, String>? httpHeaders;
  final Duration? start;
  final Duration? end;

  @override
  String toString() => 'Media($uri)';
}

class Playlist extends Playable {
  const Playlist(this.medias, {this.index = 0});
  final List<Media> medias;
  final int index;
}

enum PlaylistMode { none, single, loop }

abstract class _Track {
  const _Track(this.id, this.title, this.language);
  final String id;
  final String? title;
  final String? language;

  @override
  String toString() => '$runtimeType($id, $title, $language)';
}

class VideoTrack extends _Track {
  const VideoTrack(super.id, super.title, super.language);
  factory VideoTrack.no() => const VideoTrack('no', null, null);
  factory VideoTrack.auto() => const VideoTrack('auto', null, null);

  @override
  bool operator ==(Object other) => other is VideoTrack && other.id == id;
  @override
  int get hashCode => 0x1 ^ id.hashCode;
}

class AudioTrack extends _Track {
  const AudioTrack(super.id, super.title, super.language);
  factory AudioTrack.no() => const AudioTrack('no', null, null);
  factory AudioTrack.auto() => const AudioTrack('auto', null, null);

  @override
  bool operator ==(Object other) => other is AudioTrack && other.id == id;
  @override
  int get hashCode => 0x2 ^ id.hashCode;
}

class SubtitleTrack extends _Track {
  const SubtitleTrack(super.id, super.title, super.language);
  factory SubtitleTrack.no() => const SubtitleTrack('no', null, null);
  factory SubtitleTrack.auto() => const SubtitleTrack('auto', null, null);

  @override
  bool operator ==(Object other) => other is SubtitleTrack && other.id == id;
  @override
  int get hashCode => 0x3 ^ id.hashCode;
}

class Tracks {
  const Tracks({
    this.video = const <VideoTrack>[
      VideoTrack('auto', null, null),
      VideoTrack('no', null, null),
    ],
    this.audio = const <AudioTrack>[
      AudioTrack('auto', null, null),
      AudioTrack('no', null, null),
    ],
    this.subtitle = const <SubtitleTrack>[
      SubtitleTrack('auto', null, null),
      SubtitleTrack('no', null, null),
    ],
  });

  final List<VideoTrack> video;
  final List<AudioTrack> audio;
  final List<SubtitleTrack> subtitle;
}

class PlayerConfiguration {
  const PlayerConfiguration({
    this.title = 'media_kit',
    this.muted = false,
    this.bufferSize = 32 * 1024 * 1024,
    this.ready,
  });

  final String title;
  final bool muted;
  final int bufferSize;
  final VoidCallback? ready;
}

/// Present only so `player.platform is NativePlayer` checks compile. The
/// Harmony shim never returns one, so mpv property tuning is skipped.
abstract class PlatformPlayer {}

abstract class NativePlayer extends PlatformPlayer {
  Future<void> setProperty(String property, String value);
  Future<String> getProperty(String property);
}

class PlayerState {
  const PlayerState({
    this.playing = false,
    this.completed = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.volume = 100.0,
    this.rate = 1.0,
    this.buffering = false,
    this.playlistMode = PlaylistMode.none,
    this.tracks = const Tracks(),
    this.width,
    this.height,
    this.subtitle = const <String>['', ''],
  });

  final bool playing;
  final bool completed;
  final Duration position;
  final Duration duration;
  final double volume;
  final double rate;
  final bool buffering;
  final PlaylistMode playlistMode;
  final Tracks tracks;
  final int? width;
  final int? height;
  final List<String> subtitle;
}

class PlayerStream {
  const PlayerStream({
    required this.playing,
    required this.completed,
    required this.position,
    required this.duration,
    required this.volume,
    required this.rate,
    required this.buffering,
    required this.playlistMode,
    required this.tracks,
    required this.width,
    required this.height,
    required this.subtitle,
    required this.error,
  });

  final Stream<bool> playing;
  final Stream<bool> completed;
  final Stream<Duration> position;
  final Stream<Duration> duration;
  final Stream<double> volume;
  final Stream<double> rate;
  final Stream<bool> buffering;
  final Stream<PlaylistMode> playlistMode;
  final Stream<Tracks> tracks;
  final Stream<int?> width;
  final Stream<int?> height;
  final Stream<List<String>> subtitle;
  final Stream<String> error;
}

/// Value + broadcast stream that only emits on change (like media_kit).
class _Rx<T> {
  _Rx(this.value);
  T value;
  final StreamController<T> _controller = StreamController<T>.broadcast();
  Stream<T> get stream => _controller.stream;

  void set(T next) {
    if (_controller.isClosed || next == value) return;
    value = next;
    _controller.add(next);
  }

  Future<void> close() => _controller.close();
}

class Player {
  Player({this.configuration = const PlayerConfiguration()}) {
    _volume.value = configuration.muted ? 0.0 : 100.0;
  }

  final PlayerConfiguration configuration;

  final _Rx<bool> _playing = _Rx<bool>(false);
  final _Rx<bool> _completed = _Rx<bool>(false);
  final _Rx<Duration> _position = _Rx<Duration>(Duration.zero);
  final _Rx<Duration> _duration = _Rx<Duration>(Duration.zero);
  final _Rx<double> _volume = _Rx<double>(100.0);
  final _Rx<double> _rate = _Rx<double>(1.0);
  final _Rx<bool> _buffering = _Rx<bool>(false);
  final _Rx<PlaylistMode> _playlistMode = _Rx<PlaylistMode>(PlaylistMode.none);
  final _Rx<Tracks> _tracks = _Rx<Tracks>(const Tracks());
  final _Rx<int?> _width = _Rx<int?>(null);
  final _Rx<int?> _height = _Rx<int?>(null);
  final _Rx<List<String>> _subtitle = _Rx<List<String>>(
    const <String>['', ''],
  );
  final StreamController<String> _error = StreamController<String>.broadcast();

  /// Consumed by the media_kit_video shim to paint the AVPlayer texture.
  final ValueNotifier<VideoPlayerController?> videoPlayerController =
      ValueNotifier<VideoPlayerController?>(null);

  VideoPlayerController? _controller;
  Timer? _positionTimer;
  String? _lastError;
  bool _disposed = false;
  int _openGeneration = 0;

  /// No libmpv handle on Harmony.
  PlatformPlayer? get platform => null;

  PlayerState get state => PlayerState(
    playing: _playing.value,
    completed: _completed.value,
    position: _position.value,
    duration: _duration.value,
    volume: _volume.value,
    rate: _rate.value,
    buffering: _buffering.value,
    playlistMode: _playlistMode.value,
    tracks: _tracks.value,
    width: _width.value,
    height: _height.value,
    subtitle: _subtitle.value,
  );

  PlayerStream get stream => PlayerStream(
    playing: _playing.stream,
    completed: _completed.stream,
    position: _position.stream,
    duration: _duration.stream,
    volume: _volume.stream,
    rate: _rate.stream,
    buffering: _buffering.stream,
    playlistMode: _playlistMode.stream,
    tracks: _tracks.stream,
    width: _width.stream,
    height: _height.stream,
    subtitle: _subtitle.stream,
    error: _error.stream,
  );

  PlayerStream get streams => stream;

  Future<void> open(Playable playable, {bool play = true}) async {
    if (_disposed) return;
    final Media media = switch (playable) {
      final Media m => m,
      final Playlist p => p.medias[p.index.clamp(0, p.medias.length - 1)],
      _ => throw ArgumentError('Unsupported Playable: $playable'),
    };
    final int generation = ++_openGeneration;
    await _release();
    if (_disposed || generation != _openGeneration) return;

    final VideoPlayerController controller = _createController(media);
    _controller = controller;
    controller.addListener(_onControllerValue);
    videoPlayerController.value = controller;
    try {
      await controller.initialize();
    } catch (error) {
      _emitError('$error');
      if (identical(_controller, controller)) {
        await _release();
      }
      rethrow;
    }
    if (_disposed ||
        generation != _openGeneration ||
        !identical(_controller, controller)) {
      return;
    }
    await controller.setLooping(_playlistMode.value != PlaylistMode.none);
    await controller.setVolume((_volume.value / 100).clamp(0.0, 1.0));
    if ((_rate.value - 1.0).abs() > 0.001) {
      await controller.setPlaybackSpeed(_rate.value);
    }
    _onControllerValue();
    final Duration? start = media.start;
    if (start != null && start > Duration.zero) {
      await seek(start);
    }
    _startPositionTimer();
    if (play) {
      await this.play();
    } else {
      await controller.pause();
    }
  }

  Future<void> stop() async {
    _openGeneration++;
    await _release();
  }

  Future<void> play() async {
    final VideoPlayerController? c = _controller;
    if (c == null || !c.value.isInitialized) return;
    _completed.set(false);
    await c.play();
    _startPositionTimer();
  }

  Future<void> pause() async {
    final VideoPlayerController? c = _controller;
    if (c == null || !c.value.isInitialized) return;
    await c.pause();
    _playing.set(false);
    await _pollPosition();
  }

  Future<void> playOrPause() async {
    if (_playing.value) {
      await pause();
    } else {
      await play();
    }
  }

  Future<void> seek(Duration duration) async {
    final VideoPlayerController? c = _controller;
    if (c == null || !c.value.isInitialized) return;
    final Duration total = _duration.value;
    Duration target = duration < Duration.zero ? Duration.zero : duration;
    if (total > Duration.zero && target > total) target = total;
    _completed.set(false);
    await c.seekTo(target);
    _position.set(target);
  }

  Future<void> setPlaylistMode(PlaylistMode mode) async {
    _playlistMode.set(mode);
    await _controller?.setLooping(mode != PlaylistMode.none);
  }

  /// media_kit volume is 0–100 (up to 130); video_player is 0–1.
  Future<void> setVolume(double volume) async {
    _volume.set(volume);
    await _controller?.setVolume((volume / 100).clamp(0.0, 1.0));
  }

  Future<void> setRate(double rate) async {
    _rate.set(rate);
    await _controller?.setPlaybackSpeed(rate);
  }

  Future<void> setPitch(double pitch) async {}
  Future<void> setShuffle(bool shuffle) async {}
  Future<void> setVideoTrack(VideoTrack track) async {}
  Future<void> setAudioTrack(AudioTrack track) async {}
  Future<void> setSubtitleTrack(SubtitleTrack track) async {}

  Future<Uint8List?> screenshot({
    String? format = 'image/jpeg',
    bool includeLibassSubtitles = false,
  }) async => null;

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _openGeneration++;
    await _release();
    videoPlayerController.dispose();
    await _error.close();
    await Future.wait(<Future<void>>[
      _playing.close(),
      _completed.close(),
      _position.close(),
      _duration.close(),
      _volume.close(),
      _rate.close(),
      _buffering.close(),
      _playlistMode.close(),
      _tracks.close(),
      _width.close(),
      _height.close(),
      _subtitle.close(),
    ]);
  }

  // -- internals -----------------------------------------------------------

  Future<void> _release() async {
    _positionTimer?.cancel();
    _positionTimer = null;
    final VideoPlayerController? old = _controller;
    _controller = null;
    _lastError = null;
    if (!_disposed) videoPlayerController.value = null;
    _playing.set(false);
    _completed.set(false);
    _buffering.set(false);
    _position.set(Duration.zero);
    _duration.set(Duration.zero);
    _width.set(null);
    _height.set(null);
    if (old != null) {
      old.removeListener(_onControllerValue);
      try {
        await old.dispose();
      } catch (error) {
        debugPrint('media_kit(ohos) dispose failed: $error');
      }
    }
  }

  void _emitError(String message) {
    if (_error.isClosed || message.isEmpty || message == _lastError) return;
    _lastError = message;
    _error.add(message);
  }

  void _onControllerValue() {
    final VideoPlayerController? c = _controller;
    if (c == null || _disposed) return;
    final VideoPlayerValue v = c.value;
    if (v.hasError) {
      _emitError(v.errorDescription ?? 'video_player error');
      return;
    }
    if (!v.isInitialized) return;
    _duration.set(v.duration);
    final Size size = v.size;
    if (size.width > 0 && size.height > 0) {
      _width.set(size.width.round());
      _height.set(size.height.round());
    }
    _buffering.set(v.isBuffering);
    _playing.set(v.isPlaying);
    if (v.isCompleted && !v.isLooping) {
      _position.set(v.duration);
      _completed.set(true);
    }
  }

  void _startPositionTimer() {
    _positionTimer ??= Timer.periodic(
      const Duration(milliseconds: 100),
      (_) => unawaited(_pollPosition()),
    );
  }

  bool _polling = false;

  Future<void> _pollPosition() async {
    final VideoPlayerController? c = _controller;
    if (c == null || _disposed || _polling || !c.value.isInitialized) return;
    _polling = true;
    try {
      final Duration? position = await c.position;
      if (position != null && identical(c, _controller)) {
        _position.set(position);
      }
    } catch (_) {
      // Controller may be mid-dispose; ignore.
    } finally {
      _polling = false;
    }
  }

  static VideoPlayerController _createController(Media media) {
    final String resource = media.uri.trim();
    final VideoPlayerOptions options = VideoPlayerOptions(
      mixWithOthers: false,
      allowBackgroundPlayback: true,
    );
    final Uri? parsed = Uri.tryParse(resource);
    final String scheme = parsed?.scheme.toLowerCase() ?? '';
    if (scheme == 'http' || scheme == 'https') {
      return VideoPlayerController.networkUrl(
        parsed!,
        httpHeaders: media.httpHeaders ?? const <String, String>{},
        videoPlayerOptions: options,
      );
    }
    if (scheme == 'file') {
      return VideoPlayerController.file(
        File(parsed!.toFilePath()),
        videoPlayerOptions: options,
      );
    }
    if (resource.startsWith('asset:///')) {
      return VideoPlayerController.asset(
        resource.substring('asset:///'.length),
        videoPlayerOptions: options,
      );
    }
    if (resource.startsWith('/')) {
      return VideoPlayerController.file(
        File(resource),
        videoPlayerOptions: options,
      );
    }
    throw UnsupportedError('Unsupported media source on OHOS: $resource');
  }
}
