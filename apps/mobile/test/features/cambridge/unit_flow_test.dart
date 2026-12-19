import 'package:common_learn_english/features/cambridge/domain/cambridge_catalog.dart';
import 'package:common_learn_english/features/cambridge/domain/cambridge_mock.dart';
import 'package:common_learn_english/features/cambridge/domain/cambridge_unit.dart';
import 'package:common_learn_english/features/cambridge/domain/unit_progress.dart';
import 'package:common_learn_english/features/cambridge/presentation/cambridge_unit_screen.dart';
import 'package:common_learn_english/features/daily_path/data/guided_plan_store.dart';
import 'package:common_learn_english/features/daily_path/domain/guided_plan.dart';
import 'package:common_learn_english/features/daily_path/presentation/guided_study_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('原课到期复习优先显示并返回规划师', (WidgetTester t) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final StudyUnit course = StudyUnit('due', 'unit', '原课测试', '', (
      BuildContext ctx,
      GuidedPlanStore store,
    ) async {
      final GuidedPlan plan = store.read()
        ..finishTask('review', 'due', const PartScore(2, 2, 2));
      await store.save(plan);
      return null;
    }, isDue: (_) => true);
    final StudyUnit task = StudyUnit(
      'normal',
      'normal',
      '常规练习',
      '',
      (_, __) async => null,
    );
    await t.pumpWidget(
      MaterialApp(
        home: GuidedStudyScreen(
          account: 'test',
          track: 'ket',
          label: 'KET',
          goals: const <String>['通过'],
          menu: (_) async =>
              StudyMenu(<StudyUnit>[task], task, course: <StudyUnit>[course]),
          ask: (_) async => '',
        ),
      ),
    );
    await t.pumpAndSettle();
    final Finder target = find.textContaining('原课到期复习');
    await t.scrollUntilVisible(
      target,
      160,
      scrollable: find.byType(Scrollable).first,
    );
    await t.tap(target);
    await t.pumpAndSettle();
    expect(find.text('完成'), findsOneWidget);
    expect(find.textContaining('原课到期复习'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  test('首答全对后可自行加练，只有复习出错后才需要补弱', () {
    final UnitProgress r = UnitProgress()
      ..submit(const PartScore(3, 3, 3), <int>[], DateTime(2026, 12, 19));
    expect(r.practiceResult, '换题检验');
    r.corrected = true;
    final UnitProgress next = UnitProgress.read(r.encode());
    expect(next.practiceResult, '加练通过');
    next.review(const PartScore(1, 2, 2), DateTime(2026, 12, 20));
    expect(next.practiceResult, '建议开小灶');
    next.corrected = true;
    expect(next.practiceResult, '已补弱');
    expect(next.first, 3);
  });

  test('错题、补弱与次日复习独立计分', () {
    final DateTime today = DateTime(2026, 12, 31, 23);
    final UnitProgress r = UnitProgress()
      ..submit(const PartScore(2, 3, 3), <int>[0], today);
    expect(r.needsCoach, isTrue);
    expect(r.review(const PartScore(2, 2, 2), today), isFalse);
    expect(r.due, '2027-01-01');
    r.corrected = true;
    r.output = 'I usually visit my aunt.';
    expect(r.complete, isTrue);
    final UnitProgress next = UnitProgress.read(r.encode());
    expect(next.review(const PartScore(1, 2, 2), DateTime(2027)), isTrue);
    expect(next.needsCoach, isTrue);
    next.corrected = true;
    expect(next.review(const PartScore(2, 2, 2), DateTime(2027, 1, 2)), isTrue);
    expect(next.due, isNull);
    expect(next.first, 2);
    expect(next.lastReview, 2);
  });
  for (final CambridgeLevelId level in <CambridgeLevelId>[
    CambridgeLevelId.ket,
    CambridgeLevelId.pet,
  ]) {
    final List<CourseStep> steps = firstUnit(level);
    test('${level.name} 完整单元七道独立题及视频索引', () {
      expect(steps.length, level == CambridgeLevelId.ket ? 3 : 6);
      final Set<String> seen = <String>{};
      for (final CourseStep s in steps) {
        expect(s.seconds, greaterThan(1000));
        expect(s.exampleAt.$1, inInclusiveRange(1, s.seconds - 1));
        expect(s.video.quiz.items, hasLength(3));
        expect(s.review, hasLength(2));
        for (final MockItem q in <MockItem>[
          ...s.video.quiz.items,
          s.repair,
          ...s.review,
          s.exam,
        ]) {
          expect(seen.add(q.prompt), isTrue);
          expect(q.options[q.key], isNotEmpty);
          expect(q.reason, isNotEmpty);
        }
      }
    });
    testWidgets('${level.name} 视频返回、补弱、独立表达和单元检测', (WidgetTester t) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final GuidedPlanStore store = GuidedPlanStore(
        await SharedPreferences.getInstance(),
        account: 'test',
        track: level.name,
      );
      t.view.physicalSize = const Size(1000, 1900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      Future<void> tap(Finder f) async {
        await t.ensureVisible(f);
        await t.tap(f);
        await t.pumpAndSettle();
      }

      await t.pumpWidget(
        MaterialApp(
          home: CambridgeUnitScreen(
            level: level,
            store: store,
            openVideo:
                (
                  BuildContext ctx,
                  CourseStep s,
                  ValueChanged<List<int>> missed,
                ) async {
                  missed(<int>[1]);
                  return const PartScore(2, 3, 3);
                },
          ),
        ),
      );
      for (final (int i, CourseStep s) in steps.indexed) {
        await tap(find.textContaining('学习原课'));
        expect(find.textContaining('首次练习 2/3'), findsOneWidget);
        expect(
          find.textContaining(s.video.quiz.items[1].reason),
          findsOneWidget,
        );
        await tap(find.text('练一道变式题'));
        await tap(find.text(s.repair.options[s.repair.key]));
        await tap(find.text('完成并返回'));
        expect(find.textContaining('首次练习 2/3　已补弱'), findsOneWidget);
        if (i == 0) {
          await tap(find.text('练一道变式题'));
          await tap(
            find.text(
              s.repair.options[(s.repair.key + 1) % s.repair.options.length],
            ),
          );
          await tap(find.text('完成并返回'));
          expect(find.textContaining('首次练习 2/3　已补弱'), findsOneWidget);
        }
        await tap(find.text('开始表达'));
        await t.enterText(
          find.byType(TextFormField),
          List<String>.filled(18, 'I usually visit my aunt.').join(' '),
        );
        await t.pumpAndSettle();
        await tap(find.text('保存回答'));
        if (i + 1 < steps.length) await tap(find.text('下一讲'));
      }
      await tap(find.textContaining('开始检测'));
      for (final (int i, CourseStep s) in steps.indexed) {
        await tap(find.text(s.exam.options[s.exam.key]));
        await tap(find.text(i + 1 == steps.length ? '完成并返回' : '下一题'));
      }
      expect(find.textContaining('全部答对'), findsOneWidget);
      expect(store.read().completed, contains('learn'));
      expect(store.read().doneCount, 1);
      expect(store.read().results.length, steps.length);
    });
  }
}
