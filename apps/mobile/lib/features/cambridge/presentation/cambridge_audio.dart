import 'dart:async';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path_provider/path_provider.dart';
import '../domain/listening_content.dart';

/// Only small, explicitly requested practice recordings are cached. The
/// verified digest binds each downloaded clip to its transcript and cue.
class CambridgeAudio implements ListeningAudio {
  CambridgeAudio(this.base);
  final String base;
  int generation = 0;
  Player? active;
  Completer<void>? completion;
  bool disposed = false;
  final Map<String, File> files = <String, File>{};
  Future<File> _cached(Dialogue source) async {
    if (disposed) throw StateError('已离开听力');
    final Directory dir = Directory(
      '${(await getApplicationSupportDirectory()).path}/cambridge-listening-v1',
    );
    await dir.create(recursive: true);
    final String name = '${source.sha}.mp3';
    final File f = File('${dir.path}/$name');
    if (f.existsSync() &&
        sha256.convert(await f.readAsBytes()).toString() == source.sha) {
      return f;
    }
    final Dio dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 8),
        receiveTimeout: const Duration(seconds: 15),
      ),
    );
    try {
      final List<int>? data = (await dio.get<List<int>>(
        '$base$name',
        options: Options(responseType: ResponseType.bytes),
      )).data;
      if (data == null || sha256.convert(data).toString() != source.sha) {
        throw const FormatException('音频校验失败');
      }
      if (disposed) throw StateError('已离开听力');
      return await f.writeAsBytes(data, flush: true);
    } finally {
      dio.close(force: true);
    }
  }

  @override
  Future<void> prepare(Dialogue source) async {
    final File file = await _cached(source);
    if (disposed) throw StateError('已离开听力');
    final Player probe = Player();
    try {
      final Future<Duration> length = probe.stream.duration
          .firstWhere((Duration d) => d > Duration.zero)
          .timeout(const Duration(seconds: 6), onTimeout: () => Duration.zero);
      await probe
          .open(Media(file.path), play: false)
          .timeout(const Duration(seconds: 6));
      final Duration duration = await length;
      if ((duration.inMilliseconds - source.durationMs).abs() > 450 ||
          duration.inMilliseconds <= source.cueMs) {
        throw const FormatException('音轨时长异常');
      }
      files[source.sha] = file;
    } finally {
      await probe.dispose();
    }
  }

  @override
  Future<void> play(Dialogue source, {bool cue = false}) async {
    final int ticket = ++generation;
    await _clear();
    if (!files.containsKey(source.sha)) await prepare(source);
    if (ticket != generation || disposed) throw StateError('已停止');
    final Player p = Player();
    active = p;
    final Completer<void> done = Completer<void>();
    completion = done;
    int latest = 0;
    void finish() {
      if (!done.isCompleted) done.complete();
    }

    final List<StreamSubscription<dynamic>> subs =
        <StreamSubscription<dynamic>>[
          p.stream.position.listen((Duration d) {
            if (d.inMilliseconds > latest) latest = d.inMilliseconds;
          }),
          p.stream.error.listen((String _) => finish()),
          p.stream.completed.listen((bool value) {
            if (value) finish();
          }),
        ];
    try {
      await p
          .open(
            Media(
              files[source.sha]!.path,
              start: cue ? Duration(milliseconds: source.cueMs) : null,
            ),
          )
          .timeout(const Duration(seconds: 8));
      await done.future.timeout(
        Duration(milliseconds: source.durationMs + 5000),
      );
      if (disposed ||
          generation != ticket ||
          latest < source.durationMs - 700) {
        throw StateError('未播完');
      }
    } finally {
      for (final StreamSubscription<dynamic> sub in subs) {
        await sub.cancel();
      }
      if (identical(active, p)) await _clear();
    }
  }

  Future<void> _clear() async {
    final Completer<void>? pending = completion;
    completion = null;
    if (pending != null && !pending.isCompleted) pending.complete();
    final Player? previous = active;
    active = null;
    await previous?.dispose();
  }

  @override
  Future<void> stop() {
    generation++;
    return _clear();
  }

  @override
  void dispose() {
    disposed = true;
    unawaited(stop());
  }
}
