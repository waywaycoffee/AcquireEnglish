import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';

import '../../../import_course/data/bilibili_import_service.dart';
import '../../../player/presentation/ocr_subtitle_sampler.dart';

/// Serialize native decoding so scrolling a shelf cannot open dozens of codecs.
final Map<String, Future<String?>> _jobs = <String, Future<String?>>{};
Future<void> _tail = Future<void>.value();

Future<String?> localVideoPoster(String source) {
  String path = source;
  if (source.startsWith('file:')) {
    try {
      path = Uri.parse(source).toFilePath();
    } on FormatException {
      return Future<String?>.value();
    } on UnsupportedError {
      return Future<String?>.value();
    }
  }
  if (path.contains('\x00') ||
      !File(path).isAbsolute ||
      path.startsWith('/media/') ||
      path.startsWith('/api/')) {
    return Future<String?>.value();
  }
  return _jobs.putIfAbsent(path, () {
    final Future<String?> job = _tail.then((_) async {
      try {
        final FileStat stat = await File(path).stat();
        if (stat.type != FileSystemEntityType.file || stat.size == 0) {
          return null;
        }
        final String key = sha256
            .convert(
              utf8.encode(
                '$path|${stat.size}|${stat.modified.millisecondsSinceEpoch}',
              ),
            )
            .toString();
        final Directory temp = await getTemporaryDirectory();
        final File poster = File('${temp.path}/video-cover-$key.jpg');
        if (await poster.exists() && await poster.length() > 0) {
          return poster.path;
        }
        for (final int time in <int>[3000, 0]) {
          final Uint8List? image = await OcrSubtitleSampler.defaultCaptureFrame(
            player: null,
            videoPath: path,
            positionMs: time,
          );
          if (image == null || image.isEmpty) continue;
          final File pending = File('${poster.path}.part');
          await pending.writeAsBytes(image);
          await pending.rename(poster.path);
          return poster.path;
        }
      } on Exception {
        return null;
      }
      return null;
    });
    _tail = job.then<void>(
      (_) {
        _jobs.remove(path);
      },
      onError: (Object _) {
        _jobs.remove(path);
      },
    );
    return job;
  });
}

// Official courses previously stored the launcher icon as both course and
// episode artwork. Use the original upload's poster even for existing installs.
const Map<String, String> _seriesCovers = <String, String>{
  'british_ipa_bbc':
      'https://i0.hdslb.com/bfs/archive/9944bf5247ff93ff00afdbaf7a4a4fa2aa752d05.jpg',
  'american_ipa_20':
      'https://i2.hdslb.com/bfs/archive/b62e5226d3fea776520dbecfd94eca7d4dc93036.jpg',
  'phonics_nessy':
      'https://i0.hdslb.com/bfs/archive/c9420065a4a9738a6745c02068ba48cc5b5aa9f7.jpg',
};

String seriesPoster(String id) => _seriesCovers[id.split('-').first] ?? '';

final Map<String, Future<String?>> _remoteCovers = <String, Future<String?>>{};

Future<String?> recoverVideoPoster(String local, String bv) async {
  if (local.isNotEmpty) {
    final String? frame = await localVideoPoster(local);
    if (frame != null) return frame;
  }
  if (!RegExp(r'^BV[a-zA-Z0-9]{10}$').hasMatch(bv)) return null;
  if (_remoteCovers.length >= 80 && !_remoteCovers.containsKey(bv)) {
    _remoteCovers.remove(_remoteCovers.keys.first);
  }
  return _remoteCovers.putIfAbsent(bv, () async {
    try {
      final String? result = await BilibiliImportService.withCookie(
        '',
      ).resolveCoverImage(bv);
      if (result != null && result.isNotEmpty) return result;
    } catch (_) {}
    _remoteCovers.remove(bv);
    return null;
  });
}
