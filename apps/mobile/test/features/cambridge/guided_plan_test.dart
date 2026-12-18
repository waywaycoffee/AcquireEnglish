import 'dart:io';

import 'package:common_learn_english/features/cambridge/domain/cambridge_catalog.dart';
import 'package:common_learn_english/features/cambridge/domain/cambridge_mock.dart';
import 'package:common_learn_english/features/cambridge/domain/cambridge_paper.dart';
import 'package:common_learn_english/features/cambridge/domain/cambridge_plan.dart';
import 'package:common_learn_english/features/cambridge/domain/cambridge_video_lesson.dart';
import 'package:common_learn_english/features/cambridge/presentation/cambridge_short_lesson.dart';
import 'package:common_learn_english/features/daily_path/data/guided_plan_store.dart';
import 'package:common_learn_english/features/daily_path/domain/guided_plan.dart';
import 'package:common_learn_english/features/daily_path/presentation/guided_study_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  StudyUnit unit(String id, {String topic = 'reading'}) =>
      StudyUnit(id, topic, id, '', (_, __) async => const PartScore(1, 3, 3));
  test('分界、未答和极小样本', () {
    expect(const PartScore(0, 0, 3).mode, CoachingMode.diagnose);
    expect(const PartScore(7, 10, 10).mode, CoachingMode.reteach);
    for (final PartScore score in <PartScore>[
      const PartScore(8, 10, 10),
      const PartScore(9, 10, 10),
      const PartScore(2, 2, 2),
      const PartScore(3, 3, 4),
    ]) {
      expect(score.mode, CoachingMode.consolidate);
    }
    expect(const PartScore(3, 3, 3).mode, CoachingMode.extend);
  });
  test('复习保留弱项，新学选同类新题，跨日只清进度', () {
    final DateTime now = DateTime(2026, 12, 31);
    final GuidedPlan p = GuidedPlan(planDay(now))..targetDate = '2027-01-01';
    expect(p.daysLeft(now), 1);
    p.finishTask('learn', 'b', const PartScore(1, 3, 3));
    p.finishTask('learn', 'b', const PartScore(3, 3, 3));
    final GuidedPlan q = GuidedPlan.read(p.encode(), DateTime(2027));
    q.schedule(<StudyUnit>[unit('a', topic: 'writing'), unit('b'), unit('c')]);
    expect(q.doneCount, 0);
    expect(q.review, 'b');
    expect(q.focus, 'c');
    q.finishTask('review', 'b', const PartScore(3, 3, 3));
    expect(q.firstScores['b']!.right, 1);
    expect(q.results['b']!.right, 3);
  });
  test('AI 只能在提供的题目中选择', () {
    for (final String s in <String>[
      'error',
      '{}',
      '{"choice":3,"advice":"x"}',
      '{"choice":0,"advice":"x"}',
    ]) {
      expect(parseTutorPlan(s, 2), isNull);
    }
    expect(parseTutorPlan('{"choice":2,"advice":"先听再看"}', 2)?.choice, 1);
  });
  test('原课匹配和独立练习答案', () {
    expect(
      videoLessons[CambridgeLevelId.ket]!.matches(
        'KET01. Ice Breaking+Starting off',
      ),
      isTrue,
    );
    expect(
      videoLessons[CambridgeLevelId.pet]!.matches(
        '001  PET1. Starting off & Listening',
      ),
      isTrue,
    );
    for (final CambridgeVideoLesson v in videoLessons.values) {
      expect(v.quiz.items.length, 3);
      for (final MockItem q in v.quiz.items) {
        expect(q.options[q.key], isNotEmpty);
        expect(q.reason, isNotEmpty);
      }
    }
  });
  final String? dir = Platform.environment['CAMBRIDGE_TEST_DIR'];
  if (dir != null)
    for (final CambridgeLevel level in kCambridgeLevels) {
      test('${level.code} 不动最后两套卷', () {
        final List<ExamSet> sets = parseExams(
          File('$dir/${level.familyId}.json').readAsStringSync(),
          level,
        );
        final List<PlanPart> parts = trainingParts(sets);
        expect(parts, isNotEmpty);
        final Set<String> reserved = sets.reversed
            .take(2)
            .expand((ExamSet s) => s.papers)
            .map((PracticePaper p) => p.id)
            .toSet();
        expect(
          parts.where((PlanPart p) => reserved.contains(p.paper.id)),
          isEmpty,
        );
        expect(parts.map((PlanPart p) => p.id).toSet().length, parts.length);
      });
    }
  testWidgets('原课交卷写入今日任务、隔离账号和等级、次日复习', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final StudyUnit video = unit('video');
    final List<StudyUnit> units = <StudyUnit>[unit('a'), unit('b')];
    await tester.pumpWidget(
      MaterialApp(
        home: GuidedStudyScreen(
          account: 'alice',
          track: 'ket',
          label: 'KET',
          goals: const <String>['通过'],
          menu: (_) async => StudyMenu(units, unit('words'), elective: video),
          ask: (_) async => '{"choice":2,"advice":"先读题"}',
        ),
      ),
    );
    await tester.pumpAndSettle();
    final Finder ai = find.text('让 AI 调整今日重点');
    await tester.scrollUntilVisible(
      ai,
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(ai);
    await tester.pumpAndSettle();
    expect(
      GuidedPlanStore(prefs, account: 'alice', track: 'ket').read().focus,
      'b',
    );
    final Finder button = find.textContaining('用网盘原课');
    await tester.scrollUntilVisible(
      button,
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(button);
    await tester.pumpAndSettle();
    GuidedPlan read(String a, String t) =>
        GuidedPlanStore(prefs, account: a, track: t).read();
    final GuidedPlan p = read('alice', 'ket');
    expect(p.doneCount, 1);
    expect(p.focus, 'video');
    expect(read('bob', 'ket').doneCount, 0);
    expect(read('alice', 'pet').doneCount, 0);
    p.roll(DateTime.now().add(const Duration(days: 1)));
    p.schedule(units, elective: video);
    expect(p.review, 'video');
    expect(p.focus, isNot('video'));
    await tester.pumpWidget(const SizedBox());
  });

  for (final CambridgeVideoLesson video in videoLessons.values) {
    testWidgets('${video.id} 退出无成绩，逐题解析后交卷', (WidgetTester tester) async {
      PartScore? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (BuildContext ctx) => TextButton(
                onPressed: () async {
                  result = await Navigator.push<PartScore>(
                    ctx,
                    MaterialPageRoute<PartScore>(
                      builder: (_) => CambridgeShortLesson(video.quiz),
                    ),
                  );
                },
                child: const Text('课后练习'),
              ),
            ),
          ),
        ),
      );
      Future<void> tap(String text) async {
        await tester.ensureVisible(find.text(text));
        await tester.tap(find.text(text));
        await tester.pumpAndSettle();
      }

      await tap('课后练习');
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(result, isNull);
      await tap('课后练习');
      for (final (int i, MockItem q) in video.quiz.items.indexed) {
        await tap(q.options[i == 0 ? (q.key + 1) % q.options.length : q.key]);
        expect(find.text(q.reason), findsOneWidget);
        await tap(i == 2 ? '完成并返回' : '下一题');
      }
      expect(result?.right, 2);
      expect(result?.mode, CoachingMode.reteach);
    });
  }
}
