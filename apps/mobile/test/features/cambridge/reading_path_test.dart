import 'package:common_learn_english/features/cambridge/domain/cambridge_catalog.dart';
import 'package:common_learn_english/features/cambridge/domain/reading_content.dart';
import 'package:common_learn_english/features/cambridge/domain/reading_store.dart';
import 'package:common_learn_english/features/cambridge/presentation/reading_path.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late SharedPreferences prefs;
  late DateTime now;
  late ReadingStore s;
  ReadingStore create([
    CambridgeLevelId level = CambridgeLevelId.pet,
    String scope = 'pet.ann',
  ]) => ReadingStore(prefs, scope, level, clock: () => now);
  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'raw.exam': 'unchanged',
    });
    prefs = await SharedPreferences.getInstance();
    now = DateTime(2026, 12, 31, 23, 59);
    s = create();
  });
  test(
    '24 different lesson materials, no assessment leakage across packs or variants',
    () {
      final Set<String> materials = <String>{};
      void unique(ReadItem q) {
        expect(q.answer, inInclusiveRange(0, q.options.length - 1));
        expect(q.options.toSet(), hasLength(q.options.length));
        expect(materials.add(q.material), isTrue, reason: q.text);
      }

      expect(petMinis, hasLength(6));
      for (final int i in <int>[0, 1, 2]) {
        expect(petMinis.where((PetMini m) => m.skill == i), hasLength(2));
      }
      for (final PetMini m in petMinis) {
        for (final ReadItem q in <ReadItem>[m.model, m.fresh, m.next, m.week]) {
          unique(q);
          expect(q.skill, m.skill);
        }
        expect(m.changedAnswer, isNot(m.model.answer));
      }
      expect(materials, hasLength(24));
      diagnostic.forEach(unique);
      for (final ReadingPack p in readingPacks.values) {
        unique(p.trial);
        p.boost.forEach(unique);
        for (final List<ReadItem> f in p.forms) {
          expect(f, hasLength(4));
          expect(f.map((ReadItem q) => q.skill).toSet(), hasLength(3));
          f.forEach(unique);
        }
      }
    },
  );
  test(
    'diagnosis and skipped attempts do not replace first answers or infer a weakness from blanks',
    () async {
      for (final (int i, ReadItem q) in diagnostic.indexed) {
        await s.select(
          'd$i',
          q,
          q.skill == 0
              ? -1
              : q.skill == 1
              ? (q.answer + 1) % 3
              : q.answer,
        );
      }
      expect(s.diagnosed, isTrue);
      expect(s.suggested, 2);
      final ReadItem q = diagnostic.first;
      await s.select('d0', q, q.answer);
      expect(s.first('d0')!.choice, -1);
      expect(create(CambridgeLevelId.pet, 'pet.bob').diagnosed, isFalse);
      expect(prefs.getString('raw.exam'), 'unchanged');
    },
  );
  test(
    'review by local day, next and week gates, errors revoke stability',
    () async {
      final PetMini m = petMinis.first;
      await s.select('m0.model', m.model, m.model.answer);
      await s.select('m0.change', m.model, m.changedAnswer);
      await Future.wait(<Future<void>>[
        s.select('m0.fresh', m.fresh, m.fresh.answer),
        s.select('m0.fresh', m.fresh, -1),
      ]);
      expect(s.first('m0.fresh')!.independent, isTrue);
      expect(s.dueNow, isEmpty);
      await s.select('m0.next', m.next, m.next.answer);
      expect(s.first('m0.next'), isNull);
      now = DateTime(2027);
      expect(s.dueNow, <int>[0]);
      await s.select('m0.next', m.next, m.next.answer);
      expect(s.stable(0), isTrue);
      expect(s.dateLabel(s.due(0)!), '01-07');
      now = DateTime(2027, 1, 7);
      expect(create().dueNow, <int>[0]);
      await s.select('m0.week', m.week, -1);
      expect(s.stable(0), isFalse);
      expect(s.dueNow, isEmpty);
    },
  );
  test(
    'late retest cannot unlock both attempts on the same day, hints and uncertainty do not evidence mastery',
    () async {
      final PetMini m = petMinis.first;
      await s.select('m0.model', m.model, m.model.answer);
      await s.select('m0.change', m.model, m.changedAnswer);
      await s.select('m0.fresh', m.fresh, m.fresh.answer, help: true);
      now = now.add(const Duration(days: 10));
      await s.select('m0.next', m.next, m.next.answer);
      expect(s.stable(0), isFalse);
      expect(s.due(0), s.today + 1);
      now = now.add(const Duration(days: 1));
      await s.select('m0.week', m.week, m.week.answer, unsure: true);
      expect(s.stable(0), isFalse);
    },
  );
  for (final CambridgeLevelId level in CambridgeLevelId.values) {
    test(
      '$level offline draft, midnight resume, immutable timeout, two independent boosters',
      () async {
        final ReadingStore local = create(level);
        final ReadingSitting r = (await local.start())!;
        final ReadItem q = r.items.first;
        await local.settle(r.month, index: 0, choice: q.answer, unsure: true);
        await local.settle(r.month, index: 1, choice: -1);
        now = DateTime(2027);
        final ReadingStore second = create(level);
        expect(second.current!.month, r.month);
        expect((await second.start())!.choice(0), q.answer);
        expect(second.active!.unsure(0), isTrue);
        now = DateTime.fromMillisecondsSinceEpoch(r.end);
        final ReadingSitting report = await second.settle(
          r.month,
          index: 0,
          choice: -1,
        );
        expect(report.score, 1);
        expect(report.seconds, local.pack.minutes * 60);
        expect(report.skips, 1);
        expect(report.blanks, 2);
        final List<ReadingSitting> results = await Future.wait(
          <Future<ReadingSitting>>[
            second.settle(r.month, submit: true),
            local.settle(r.month, submit: true),
          ],
        );
        expect(
          results.every((ReadingSitting item) => item.submitted == r.end),
          isTrue,
        );
        expect(second.history, hasLength(1));
        expect(report.priorities.toSet(), hasLength(2));
        for (final int i in report.priorities) {
          final ReadItem item = second.pack.boost[i];
          await local.select('boost.${r.month}.$i', item, item.answer);
        }
        expect(second.read(r.month)!.score, 1);
        expect(prefs.getString('raw.exam'), 'unchanged');
        expect((await second.start())!.form, isNot(r.form));
        expect(create(level, 'new').history, isEmpty);
      },
    );
  }
  test(
    'seen passage even with changed options excludes the whole form, exhausted pool offers no scored repeat',
    () async {
      final ReadItem q = s.pack.forms.first.first;
      await s.markSeen(
        ReadItem(
          q.skill,
          q.text.toUpperCase(),
          q.ask,
          q.options.reversed.toList(),
          1,
          '',
        ),
      );
      expect(s.freshForm, 1);
      final ReadingSitting r = (await s.start())!;
      await s.seenDuring(r.month);
      final ReadingSitting done = await s.settle(r.month, submit: true);
      expect(done.reviewOnly, isTrue);
      now = DateTime(2027);
      expect(s.freshForm, isNull);
      expect(await s.start(), isNull);
    },
  );
  Future<void> mount(WidgetTester t, {AskReadingTutor? ask}) async {
    t.view.physicalSize = const Size(500, 1700);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ReadingEntry(s, ask ?? (String prompt) async => ''),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, String label) async {
    final Finder f = find.text(label);
    expect(f, findsOneWidget, reason: label);
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  Future<void> answer(WidgetTester t, ReadItem q, {int? index}) async {
    final int i = index ?? q.answer;
    await tap(t, '${"ABCD"[i]}   ${q.options[i]}');
    await tap(t, '提交首答');
  }

  testWidgets(
    'new PET learner diagnoses, takes short lesson and sees only due unseen prompts the next day',
    (WidgetTester t) async {
      await mount(t);
      await tap(t, 'PET 阅读 · 为朋友安排活动');
      await tap(t, '开始 6 题短诊断');
      for (final (int i, ReadItem q) in diagnostic.indexed) {
        await answer(t, q);
        await tap(t, i == 5 ? '查看学习起点' : '下一题');
      }
      final PetMini m = petMinis.first;
      await tap(t, '建议先练 · ${m.title}');
      await answer(t, m.model);
      await tap(t, '合上原文，解释理由');
      expect(find.text(m.model.text), findsNothing);
      await tap(t, '试试改变条件');
      await answer(t, m.model, index: m.changedAnswer);
      await tap(t, '挑战独立新题');
      await answer(t, m.fresh);
      await tap(t, '查看复测计划');
      expect(find.text(m.next.text), findsNothing);
      await tap(t, '回到学习计划');
      now = DateTime(2027);
      await t.pageBack();
      await t.pumpAndSettle();
      await tap(t, 'PET 阅读 · 为朋友安排活动');
      await tap(t, '今日复测 · ${m.title}');
      await answer(t, m.next);
      expect(s.stable(0), isTrue);
      expect(find.text(m.week.text), findsNothing);
    },
  );
  testWidgets(
    'trial is not a sitting, back resumes with saved choice, AI failure and retry leave score intact',
    (WidgetTester t) async {
      bool fail = true;
      await mount(
        t,
        ask: (String prompt) async {
          if (fail) throw StateError('offline');
          return '已核对时间条件';
        },
      );
      await tap(t, '月度阅读 · 个人挑战');
      await tap(t, '先试做 1 题');
      await answer(t, s.pack.trial);
      await tap(t, '完成并返回');
      expect(s.history, isEmpty);
      await tap(t, '确认开始计时');
      await tap(t, 'C   1 pm');
      await t.pageBack();
      await t.pumpAndSettle();
      await tap(t, '月度阅读 · 个人挑战');
      expect(s.active!.choice(0), 2);
      await tap(t, '交卷');
      await tap(t, '确认交卷');
      expect(s.current!.score, 1);
      final Finder field = find.byType(TextField);
      await t.scrollUntilVisible(
        field,
        400,
        scrollable: find.byType(Scrollable).first,
      );
      await t.enterText(field, 'The noon tour does not run.');
      await t.pumpAndSettle();
      await tap(t, '请 AI 点评依据');
      expect(find.textContaining('草稿已保留'), findsOneWidget);
      fail = false;
      await tap(t, '重试反馈');
      expect(find.text('已核对时间条件'), findsOneWidget);
      expect(s.current!.score, 1);
    },
  );

  testWidgets(
    'expiry after returning with a draft shows the last valid answer and no late edit',
    (WidgetTester t) async {
      final ReadingSitting r = (await s.start())!;
      await s.settle(r.month, index: 0, choice: 2);
      now = DateTime.fromMillisecondsSinceEpoch(r.end + 1000);
      await mount(t);
      await tap(t, '月度阅读 · 个人挑战');
      expect(find.textContaining('已到时'), findsOneWidget);
      expect(s.read(r.month)!.score, 1);
      expect(s.read(r.month)!.submitted, r.end);
      expect(s.history, hasLength(1));
    },
  );
  testWidgets(
    'a familiar passage converts to ungraded practice and no new form is recycled',
    (WidgetTester t) async {
      await s.markSeen(s.pack.forms.last.first);
      await mount(t);
      await tap(t, '月度阅读 · 个人挑战');
      await tap(t, '确认开始计时');
      await tap(t, '我看过这篇原文');
      await tap(t, '确认见过');
      await tap(t, '交卷');
      await tap(t, '确认交卷');
      expect(s.current!.reviewOnly, isTrue);
      now = DateTime(2027);
      await t.pageBack();
      await t.pumpAndSettle();
      await tap(t, '月度阅读 · 个人挑战');
      expect(find.text('确认开始计时'), findsNothing);
      await tap(t, '普通练习 · 不计分');
      await answer(t, s.pack.trial);
      expect(s.history, hasLength(1));
    },
  );
}
