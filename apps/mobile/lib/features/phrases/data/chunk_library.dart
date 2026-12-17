import '../domain/teaching_skill.dart';
import 'dart:convert';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart' show FlutterError, FlutterErrorDetails;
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

ChunkLibrary mergePhotoBook(ChunkLibrary base, ChunkLibrary batch) {
  final byId = {for (final c in base.lessons) c.id: c};
  for (final c in batch.lessons) {
    if (!c.id.startsWith('ext.factory.') || c.skill == null) continue;
    final old = byId[c.id];
    if (old != null && old.phrase != c.phrase)
      throw const FormatException('Conflicting sense ID');
    byId[c.id] = c;
  }
  return ChunkLibrary(byId.values.toList());
}

ChunkLibrary _photoSnapshot(String raw, String expected) {
  if (sha256.convert(utf8.encode(raw)).toString() != expected)
    throw const FormatException('Photo pack mismatch');
  return parseChunkBook(jsonDecode(raw) as Map<String, dynamic>);
}

class ChunkLibraryNotifier extends Notifier<ChunkLibrary> {
  ChunkLibrary? _photo;
  static const _expected = String.fromEnvironment('PHOTO_PACK_SHA256');
  static const _installed = 'photo.verified.hf1000.v1';
  Future<void> _loadPhoto(String? previous) async {
    try {
      final raw = _expected.isEmpty
          ? previous!
          : await rootBundle.loadString('assets/data/photo-approved.json');
      final expected = _expected.isEmpty
          ? '1cd26d64320ce144e65e13176f66ec6902d3d10e856a669754f9f50382ca6943'
          : _expected;
      final photo = await Isolate.run(() => _photoSnapshot(raw, expected));
      if (!ref.mounted) return;
      final merged = mergePhotoBook(state, photo);
      _photo = photo;
      state = merged;
      if (raw != previous && Hive.isBoxOpen('prefs'))
        await Hive.box<String>('prefs').put(_installed, raw);
    } catch (error) {
      FlutterError.reportError(
        FlutterErrorDetails(exception: error, library: 'photo lessons'),
      );
    }
  }

  @override
  ChunkLibrary build() {
    final previous = Hive.isBoxOpen('prefs')
        ? Hive.box<String>('prefs').get(_installed)
        : null;
    if (_expected.isNotEmpty || previous != null) _loadPhoto(previous);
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
    final merged = _photo == null ? updated : mergePhotoBook(updated, _photo!);
    final keys = {for (final c in merged.lessons) c.id: c.phrase};
    if (state.lessons.any((c) => keys[c.id] != c.phrase))
      throw const FormatException('Incomplete update');
    if (Hive.isBoxOpen('prefs'))
      await Hive.box<String>('prefs').put(_cacheKey, raw);
    if (ref.mounted)
      state = _photo == null ? updated : mergePhotoBook(updated, _photo!);
    return merged.lessons.length;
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
