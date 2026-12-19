import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:common_learn_english/features/cambridge/domain/cambridge_catalog.dart';
import 'package:common_learn_english/features/cambridge/domain/cambridge_paper.dart';
import 'package:common_learn_english/features/cambridge/domain/cambridge_session.dart';
import 'package:common_learn_english/features/cambridge/presentation/cambridge_papers_screen.dart';
import 'package:common_learn_english/features/daily_path/data/guided_plan_store.dart';

ExamSet sample() => ExamSet('模拟', [
  for (var i = 0; i < 2; i++)
    PracticePaper(
      'ket01.$i',
      '卷$i',
      1,
      [
        for (var n = 0; n < 5; n++)
          PaperSection(
            'part$n',
            '',
            2,
            [],
            ['B'],
            n,
            questions: [
              ExamQuestion({'stem': 'stem$n', 'explanation': '解析内容'}, 2),
            ],
          ),
      ],
      [],
      [],
    ),
  PracticePaper(
    'ket01.2',
    '听力',
    1,
    [
      PaperSection('listen', '', 2, [], ['A'], 0),
    ],
    ['x.mp3'],
    [],
  ),
]);

void main() {
  test('连续计时跨卷恢复，保留答案和评分', () {
    final exam = sample();
    exam.papers.first.sections.add(
      PaperSection('writing', '', -1, [], ['Write'], 5),
    );
    final r = MockRun(exam, 0);
    r.rows.first.first = 'B';
    r.expire(125000);
    expect(r.current, 2);
    expect(r.deadline, 180000);
    r.position = 800;
    r.marks['ket01.0:5'] = TutorMark.parse(
      '{"bands":[2,3,5],"feedback":"ok"}',
      3,
    );
    final copy = MockRun.read(exam, r.encode())!;
    expect(copy.position, 800);
    expect(copy.marks['ket01.0:5']!.total, 10);
    copy.expire(190000);
    expect(copy.done, isTrue);
    expect(copy.finished, 180000);
    expect(copy.right, 1);
    expect(MockRun.read(exam, '{}'), isNull);
  });
  test('拒绝无效评分和无效切片', () {
    for (final input in [
      '{}',
      '{"bands":[4,6],"feedback":"ok"}',
      '{"bands":[3],"feedback":"ok"}',
    ]) {
      expect(() => TutorMark.parse(input, 2), throwsA(isA<Exception>()));
    }
    expect(
      ExamQuestion({'audioTrack': 0, 'startMs': 200, 'endMs': 100}, 2).clip,
      isNull,
    );
    expect(
      ExamQuestion({'audioTrack': 0, 'startMs': 100, 'endMs': 200}, 2).clip,
      (0, 100, 200),
    );
  });
  testWidgets('模拟交卷切到下一卷，隐藏解析，保留分卷练习记录', (tester) async {
    final exam = sample();
    SharedPreferences.setMockInitialValues({
      exam.papers.first.storageKey: 'original',
    });
    final prefs = await SharedPreferences.getInstance();
    final run = MockRun(exam, DateTime.now().millisecondsSinceEpoch);
    await tester.pumpWidget(
      MaterialApp(
        home: CambridgeFullExam(
          run,
          '',
          prefs,
          'test',
          GuidedPlanStore(prefs, account: 'a', track: 'ket'),
        ),
      ),
    );
    expect(find.text('stem0'), findsOneWidget);
    await tester.tap(find.text('B'));
    await tester.pump();
    await tester.tap(find.text('交卷'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('交卷').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('第 2 / 3 卷'), findsOneWidget);
    expect(find.textContaining('解析内容'), findsNothing);
    expect(MockRun.read(exam, prefs.getString('test'))!.rows.first.first, 'B');
    expect(prefs.getString(exam.papers.first.storageKey), 'original');
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('退出超时后直接进入整套报告，打开错题复盘', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final run = MockRun(sample(), 0);
    await tester.pumpWidget(
      MaterialApp(
        home: CambridgeFullExam(
          run,
          '',
          prefs,
          'expired',
          GuidedPlanStore(prefs, account: 'a', track: 'ket'),
        ),
      ),
    );
    expect(find.text('模考成绩单'), findsOneWidget);
    expect(find.text('客观题 0 / 11'), findsOneWidget);
    await tester.tap(find.text('卷0'));
    await tester.pumpAndSettle();
    expect(find.textContaining('解析内容'), findsOneWidget);
    expect(find.text('交卷'), findsNothing);
  });
  final dir = Platform.environment['CAMBRIDGE_TEST_DIR'];
  if (dir != null)
    for (final level in kCambridgeLevels) {
      test('${level.code} 可选逐题字段向后兼容，错位数据回退到原页', () {
        final String raw = File(
          '$dir/${level.id.name}.json',
        ).readAsStringSync();
        final data = jsonDecode(raw);
        final part = data['sets'][0]['papers'][0]['sections'][0];
        final count = (part['keys'] as List).length;
        part['passage'] = 'A test passage';
        part['questions'] = [
          for (var i = 0; i < count; i++)
            {
              'stem': 'Prompt $i',
              'evidence': 'Quote $i',
              'options': ['one'],
            },
        ];
        PaperSection first() => parseExams(
          jsonEncode(data),
          level,
        ).first.papers.first.sections.first;
        expect(first().passage, 'A test passage');
        expect(first().questions.last.evidence, 'Quote ${count - 1}');
        expect(first().questions.first.options, isEmpty);
        part['questions'].removeLast();
        expect(first().questions, isEmpty);
        expect(first().pages, isNotEmpty);
      });
      test('${level.code} 全量套卷顺序提交、重载、满分和零分', () {
        final sets = parseExams(
          File('$dir/${level.id.name}.json').readAsStringSync(),
          level,
        );
        for (final exam in sets) {
          var r = MockRun(exam, 0);
          expect(r.skills.every((s) => s.raw == 0), isTrue);
          while (!r.done) {
            for (final part in r.paper.sections) {
              for (final (j, key) in part.keys.indexed) {
                r.rows[r.current][part.start + j] = key.split('/').first;
              }
            }
            r.advance(r.deadline);
            r = MockRun.read(exam, r.encode())!;
          }
          expect(r.right, r.total);
          expect(r.skills.map((s) => s.raw).toList(), switch (level.id.name) {
            'ket' => [30, 25],
            'pet' => [32, 25],
            _ => [42, 28, 30],
          });
        }
      });
    }
}
