import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'package:crypto/crypto.dart';
import '../../digital_human/domain/scene_word_label.dart';
import 'photo_cut.dart';

typedef AlbumShot = ({String path, List<SceneWordLabel> labels});

class PhotoAlbum {
  PhotoAlbum(Directory root, String account)
    : dir = Directory(
        '${root.path}/scene_lessons/${sha256.convert(utf8.encode(account))}',
      );
  final Directory dir;
  Future<List<AlbumShot>> list() async {
    if (!await dir.exists()) return [];
    final files = await dir
        .list()
        .where((f) => f is File && f.path.endsWith('.json'))
        .toList();
    files.sort((a, b) => b.path.compareTo(a.path));
    final rows = <AlbumShot>[];
    for (final file in files) {
      try {
        final path = file.path.replaceFirst(RegExp(r'\.json$'), '.jpg');
        if (!await File(path).exists()) continue;
        final raw = jsonDecode(await File(file.path).readAsString()) as List;
        final labels = raw
            .whereType<Map<String, dynamic>>()
            .map(SceneWordLabel.fromJson)
            .toList();
        if (labels.isNotEmpty) rows.add((path: path, labels: labels));
      } catch (_) {
        continue;
      }
    }
    return rows;
  }

  Future<void> save(String path, List<SceneWordLabel> labels) async {
    if (labels.isEmpty) return;
    final bytes = await Isolate.run(() => photoPreview(path));
    await dir.create(recursive: true);
    final base = '${dir.path}/${DateTime.now().microsecondsSinceEpoch}';
    final file = File('$base.jpg');
    try {
      await file.writeAsBytes(bytes, flush: true);
      await File('$base.json').writeAsString(
        jsonEncode([
          for (final l in labels)
            {
              'word': l.word,
              'source': l.source,
              'chinese': l.chinese,
              'anchor_x': l.anchorX,
              'anchor_y': l.anchorY,
            },
        ]),
        flush: true,
      );
    } catch (_) {
      if (await file.exists()) await file.delete();
      rethrow;
    }
  }

  Future<void> remove(AlbumShot shot) async {
    if (File(shot.path).parent.path != dir.path || !shot.path.endsWith('.jpg'))
      throw ArgumentError('Wrong album');
    for (final p in [
      shot.path,
      shot.path.replaceFirst(RegExp(r'\.jpg$'), '.json'),
    ]) {
      final f = File(p);
      if (await f.exists()) await f.delete();
    }
  }
}
