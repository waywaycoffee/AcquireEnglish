import 'dart:async';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path_provider/path_provider.dart';
import '../domain/listening_content.dart';

/// Retry transient failures only. A failed preflight must never create a sitting.
Future<List<int>> fetchListeningBytes(
  String expectedDigest,
  Future<List<int>?> Function() download,
  bool Function() cancelled, {
  Duration backoff = const Duration(milliseconds: 450),
}) async {
  for (int attempt = 0; ; attempt++) {
    if (cancelled()) throw StateError('已停止');
    try {
      final List<int>? bytes = await download();
      if (bytes == null || sha256.convert(bytes).toString() != expectedDigest) {
        throw const FormatException('音频校验失败');
      }
      return bytes;
    } on DioException catch (e) {
      final int status = e.response?.statusCode ?? 0;
      final bool transient = switch (e.type) {
        DioExceptionType.connectionTimeout ||
        DioExceptionType.connectionError ||
        DioExceptionType.receiveTimeout ||
        DioExceptionType.sendTimeout => true,
        DioExceptionType.badResponse => status == 408 || status >= 500,
        _ => false,
      };
      if (!transient || attempt >= 2 || cancelled()) rethrow;
      await Future<void>.delayed(backoff * (attempt + 1));
    }
  }
}

/// Only small, explicitly requested practice recordings are cached. The
/// verified digest binds each downloaded clip to its transcript and cue.
class CambridgeAudio implements ListeningAudio {
  CambridgeAudio(this.base);
  final String base;
  int generation = 0;
  Player? active;
  final Set<CancelToken> downloads = <CancelToken>{};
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
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 12),
      ),
    );
    final CancelToken token = CancelToken();
    downloads.add(token);
    try {
      final List<int> data = await fetchListeningBytes(
        source.sha,
        () async => (await dio.get<List<int>>(
          '$base$name',
          cancelToken: token,
          options: Options(responseType: ResponseType.bytes),
        )).data,
        () => disposed || token.isCancelled,
      );
      if (disposed || token.isCancelled) throw StateError('已停止');
      return await f.writeAsBytes(data, flush: true);
    } finally {
      downloads.remove(token);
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
    for (final CancelToken t in downloads) {
      t.cancel();
    }
    return _clear();
  }

  @override
  void dispose() {
    disposed = true;
    unawaited(stop());
  }
}
