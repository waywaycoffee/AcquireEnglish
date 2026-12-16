import '../domain/teaching_skill.dart';
import 'dart:convert';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_ce/hive.dart';

import '../../sync/data/acquire_api_client.dart';
import '../domain/chunk_course.dart';

const _cacheKey = 'chunk_studio_v1.snapshot';

ChunkLibrary parseChunkBook(
  Map<String, dynamic> data, {
  bool allowReview = false,
}) {
  final rows = data['words'];
  if ((!allowReview && data.containsKey('reviewOnly')) ||
      data['id'] != 'chunk_studio_v1' ||
      data['schema'] != 1 ||
      rows is! List ||
      rows.isEmpty ||
      rows.length > 50000 ||
      sha256.convert(utf8.encode(jsonEncode(rows))).toString() !=
          data['version']) {
    throw const FormatException('Invalid chunk snapshot');
  }
  final ids = <String>{};
  final senses = <String>{
    for (final c in chunkCourse) '${c.phrase.toLowerCase()}|${c.meaning}',
  };
  final extra = <ChunkSense>[];
  for (final row in rows) {
    if (row is! Map<String, dynamic>)
      throw const FormatException('Invalid lesson');
    String field(String key) {
      final value = row[key];
      if (value is! String || value.trim().isEmpty || value.length > 200)
        throw FormatException(key);
      return value;
    }

    final c = ChunkSense(
      field('senseId'),
      field('word'),
      field('gloss'),
      field('topic'),
      field('setup'),
      field('line'),
      field('question'),
      cues: _readCues(row['cues']),
      skill: TeachingSkill.read(row['skill'], field('word')),
    );
    if (!RegExp(r'^ext\.[a-z][a-z0-9.-]{1,55}$').hasMatch(c.id) ||
        !ids.add(c.id) ||
        !senses.add('${c.phrase.toLowerCase()}|${c.meaning}') ||
        !{school, home, travel}.contains(c.scene) ||
        c.answer.toLowerCase() != c.phrase ||
        c.example != row['example'] ||
        !c.question.endsWith('?') ||
        !RegExp("^[a-z']+( [a-z']+){1,7}\$").hasMatch(c.phrase)) {
      throw FormatException('Invalid card: ${c.id}');
    }
    extra.add(c);
  }
  return ChunkLibrary([...chunkCourse, ...extra]);
}

final chunkLibraryProvider =
    NotifierProvider<ChunkLibraryNotifier, ChunkLibrary>(
      ChunkLibraryNotifier.new,
    );

class ChunkLibraryNotifier extends Notifier<ChunkLibrary> {
  @override
  ChunkLibrary build() {
    if (Hive.isBoxOpen('prefs')) {
      final raw = Hive.box<String>('prefs').get(_cacheKey);
      if (raw != null) {
        try {
          return parseChunkBook(jsonDecode(raw) as Map<String, dynamic>);
        } on FormatException {
          return defaultLibrary;
        } on TypeError {
          return defaultLibrary;
        }
      }
    }
    return defaultLibrary;
  }

  Future<int> refresh() async {
    final data = await ref.read(acquireApiClientProvider).downloadChunkStudio();
    final (updated, raw) = await Isolate.run(() => _prepareSnapshot(data));
    if (!ref.mounted) return updated.lessons.length;
    final keys = {for (final c in updated.lessons) c.id: c.phrase};
    if (state.lessons.any((c) => keys[c.id] != c.phrase))
      throw const FormatException('Incomplete update');
    if (Hive.isBoxOpen('prefs'))
      await Hive.box<String>('prefs').put(_cacheKey, raw);
    if (ref.mounted) state = updated;
    return updated.lessons.length;
  }
}

(ChunkLibrary, String) _prepareSnapshot(Map<String, dynamic> data) =>
    (parseChunkBook(data), jsonEncode(data));

List<String> _readCues(Object? raw) {
  if (raw == null) return const [];
  if (raw is! List ||
      raw.length > 32 ||
      raw.any((v) => v is! String || !RegExp(r"^[a-z']{1,32}$").hasMatch(v)))
    throw const FormatException('Invalid sense cues');
  return List<String>.from(raw);
}
