import 'dart:convert';
import 'dart:io';

import 'package:common_learn_english/features/cambridge/domain/cambridge_catalog.dart';
import 'package:common_learn_english/features/cambridge/domain/cambridge_lessons.dart';
import 'package:common_learn_english/features/cambridge/domain/cambridge_paper.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final level in kCambridgeLevels) {
    test('${level.code} 每个 Part 有一节题型课', () {
      final lessons = lessonsFor(level.id);
      expect(lessons.length, level.papers.length);
      for (final (i, paper) in level.papers.indexed) {
        expect(lessons[i], hasLength(paper.parts.length));
        expect(lessons[i].every((s) => s.isNotEmpty), isTrue);
      }
    });
    final dir = Platform.environment['CAMBRIDGE_TEST_DIR'];
    if (dir != null)
      test('${level.code} 已发布套卷均可解析和判分', () {
        final sets = parseExams(
          File('$dir/${level.id.name}.json').readAsStringSync(),
          level,
        );
        expect(
          sets.length,
          greaterThanOrEqualTo(level.id == CambridgeLevelId.fce ? 4 : 6),
        );
        for (final set in sets) {
          for (final p in set.papers) {
            final answers = [
              for (final s in p.sections)
                for (final key in s.keys) key.split('/').first,
            ];
            expect(p.errors(answers), isEmpty);
            expect(
              p.errors(List.filled(p.count, '')),
              hasLength(p.objectiveCount),
            );
          }
        }
      });
  }
  test('只批改客观题，接受不同大小写、弯引号和答案变体', () {
    final a = PaperSection('gap', '', 0, [], ["has not/haven’t", 'from'], 0);
    final b = PaperSection('essay', '', -1, [], ['An essay'], 2);
    final paper = PracticePaper('ket.0', 'test', 60, [a, b], [], []);
    final result = PaperResult([" Haven't ", '', ''], 500, false);
    expect(paper.errors(result.answers), [1]);
    expect(paper.objectiveCount, 2);
    expect(PaperResult.read(result.encode(), paper)!.deadline, 500);
    expect(PaperResult.read('broken', paper), isNull);
    expect(PaperResult.read(jsonEncode({'answers': []}), paper), isNull);
  });
  test('拒绝错误级别的目录', () {
    expect(
      () => parseExams('{"level":"pet","schema":1}', kCambridgeLevels.first),
      throwsFormatException,
    );
  });
}
