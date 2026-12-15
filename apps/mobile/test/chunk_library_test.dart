import 'dart:convert';
import 'dart:io';

import 'package:common_learn_english/features/phrases/data/chunk_library.dart';
import 'package:common_learn_english/features/phrases/domain/chunk_course.dart';
import 'package:common_learn_english/features/phrases/domain/chunk_practice.dart';
import 'package:common_learn_english/features/player/presentation/widgets/subtitle_chunk_highlight.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const preview = String.fromEnvironment('CHUNK_PREVIEW');
  if (preview.isNotEmpty) {
    test('Python snapshot keeps every example reachable and playable', () {
      final snapshot =
          jsonDecode(File(preview).readAsStringSync()) as Map<String, dynamic>;
      if (snapshot['reviewOnly'] == true) {
        expect(() => parseChunkBook(snapshot), throwsFormatException);
      }
      final lib = parseChunkBook(snapshot, allowReview: true);
      if (snapshot['reviewOnly'] == true) expect(lib.lessons, hasLength(300));
      expect(lib.lessons.length, greaterThan(chunkCourse.length));
      for (final c in lib.lessons) {
        expect(
          contextualLessons(c.example, library: lib),
          contains(c),
          reason: c.example,
        );
        for (final task in ChunkTask.values.take(4)) {
          final quiz = challengeFor(c, task, 11, lessons: lib.lessons);
          expect(quiz.options.toSet(), hasLength(quiz.options.length));
          expect(quiz.options.where((o) => o == quiz.answer), hasLength(1));
        }
      }
    });
  }
  final word = {
    'senseId': 'ext.go.home',
    'word': 'go home',
    'gloss': '回家',
    'topic': '校园',
    'setup': 'Class ends.',
    'line': 'We [go home] now.',
    'example': 'We go home now.',
    'question': 'When do we go home?',
  };
  Map<String, dynamic> pack(List<Map<String, String>> rows) => {
    'id': 'chunk_studio_v1',
    'schema': 1,
    'version': sha256.convert(utf8.encode(jsonEncode(rows))).toString(),
    'words': rows,
  };
  test(
    'validated extension joins subtitle index without mutating builtins',
    () {
      final lib = parseChunkBook(pack([word]));
      expect(contextualLessons('go home'), isEmpty);
      expect(
        contextualLessons('go home', library: lib).single.cardId,
        'phrase-chunk-v1-ext.go.home',
      );
      expect(
        SubtitleChunkHighlighter(
          [],
          includeCourse: true,
          courseLibrary: lib,
        ).matchLine('We go home.').keys,
        [1, 2],
      );
    },
  );
  test('reject bad digest, duplicate ID, wrong scene and broken cloze', () {
    for (final data in [
      {
        ...pack([word]),
        'version': 'stale',
      },
      pack([word, word]),
      pack([
        {...word, 'topic': 'unknown'},
      ]),
      pack([
        {...word, 'line': '[go] home'},
      ]),
    ]) {
      expect(() => parseChunkBook(data), throwsFormatException);
    }
  });
}
