import 'package:common_learn_english/features/cambridge/domain/cambridge_catalog.dart';
import 'package:common_learn_english/features/cambridge/domain/listening_content.dart';
import 'package:common_learn_english/features/cambridge/domain/reading_content.dart';
import 'package:common_learn_english/features/cambridge/domain/reading_store.dart';
import 'package:common_learn_english/features/cambridge/domain/skill_path.dart';
import 'package:common_learn_english/features/cambridge/presentation/cambridge_audio.dart';
import 'package:common_learn_english/features/cambridge/presentation/reading_path.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeAudio implements ListeningAudio {
  final List<String> prepared = <String>[];
  bool fail = false;
  bool cuePlayed = false;
  @override
  Future<void> prepare(Dialogue d) async {
    prepared.add(d.sha);
    if (fail) throw StateError('unavailable');
  }

  @override
  Future<void> play(Dialogue d, {bool cue = false}) async {
    if (fail) throw StateError('interrupted');
    cuePlayed = cue;
  }

  @override
  Future<void> stop() async {}
  @override
  void dispose() {}
}

void main() {
  late DateTime now;
  late SharedPreferences prefs;
  late FakeAudio audio;
  ReadingStore create(CambridgeLevelId level, [String scope = 'abc']) =>
      ReadingStore(prefs, scope, level, clock: () => now);
  setUp(() async {
    now = DateTime(2026, 12, 31, 23, 59);
    SharedPreferences.setMockInitialValues(<String, Object>{'raw': 'keep'});
    prefs = await SharedPreferences.getInstance();
    audio = FakeAudio();
  });
  test(
    '31 distinct tracks, key in bounds, no repeated transcript or disclosed answer',
    () {
      final Set<String> seen = <String>{};
      final Set<String> hashes = <String>{};
      for (final List<Dialogue> group in dialogues.values) {
        for (final Dialogue q in group) {
          expect(q.durationMs - q.cueMs, greaterThan(1000));
          expect(q.cueMs, greaterThan(1000));
          expect(q.text.split('\n'), hasLength(2));
          expect(q.sha, matches(RegExp(r'^[a-f0-9]{64}$')));
          expect(seen.add(q.material), isTrue);
          expect(hashes.add(q.sha), isTrue);
          expect(q.blind.text, isNot(contains(q.evidence)));
          expect(q.options.toSet(), hasLength(3));
          expect(q.answer, inInclusiveRange(0, 2));
        }
      }
      expect(seen, hasLength(31));
      for (final List<ReadItem> pack in topicItems) {
        for (final ReadItem q in pack) {
          expect(seen.add(q.material), isTrue);
        }
      }
    },
  );
  test(
    'FCE checks keyword, spelling variants, contractions and polarity without awarding unknown semantics',
    () {
      final Transformation q = transformations.first;
      for (final Transformation t in transformations) {
        for (final String v in t.accept) {
          expect(t.check(v).mark, Mark.correct);
        }
      }
      expect(q.check('NOT   TRAVELED BY TRAIN FOR.').mark, Mark.correct);
      for (final String raw in <String>[
        'for',
        'not been on the train for',
        'not travelled by train since',
        'not travelled by train before',
        'I’ve travelled by train for',
      ]) {
        expect(q.check(raw).mark, Mark.retry);
      }
      expect(q.check('often travelled by train for').mark, Mark.review);
      expect(transformations[1].check('not so costly as').mark, Mark.correct);
    },
  );
  test(
    'PET prompt evidence and reasons are evaluated separately from word count',
    () {
      expect(activityMail.missing('Yes', <int>[0, 2]), <String>[
        activityMail.points[1],
        activityMail.points[3],
      ]);
      expect(activityMail.reasonPresent('Yes'), isFalse);
      expect(activityMail.reasonPresent(activityMail.example), isTrue);
      expect(clubMessage.points.length, 3);
    },
  );
  for (final CambridgeLevelId level in CambridgeLevelId.values) {
    test(
      '$level listening preflight, failed download, cancellation, expiry and fresh follow-up',
      () async {
        final ReadingStore original = create(level);
        final ListeningStore s = ListeningStore(original);
        final Dialogue trial = s.clips.first;
        expect(s.pack.minutes, <int>[4, 5, 6][level.index]);
        expect(s.pack.forms.first.map((ReadItem q) => q.skill).toSet(), <int>{
          0,
          1,
          2,
        });
        expect(await s.begin(audio, () => true), isNull);
        await expectLater(s.start(), throwsStateError);
        audio.fail = true;
        await expectLater(s.soundCheck(audio), throwsStateError);
        expect(s.checked, isFalse);
        audio.fail = false;
        await s.soundCheck(audio);
        audio.fail = true;
        await expectLater(s.begin(audio, () => true), throwsStateError);
        expect(s.history, isEmpty);
        audio.fail = false;
        int visits = 0;
        expect(await s.begin(audio, () => ++visits < 3), isNull);
        expect(s.history, isEmpty);
        audio.prepared.clear();
        final ReadingSitting r = (await s.begin(audio, () => true))!;
        expect(audio.prepared, hasLength(3));
        expect(r.items, isNot(contains(trial)));
        final int key = r.items.first.answer;
        await s.settle(r.month, index: 0, choice: key);
        expect(s.active!.blanks, 3);
        await s.markHeard(r, 0);
        await s.settle(r.month, index: 0, choice: key);
        final ListeningStore restored = ListeningStore(create(level));
        expect(restored.active!.choice(0), key);
        expect(restored.heard(r, 0), isTrue);
        expect(original.history, isEmpty);
        expect(ListeningStore(create(level, 'other')).history, isEmpty);
        now = DateTime.fromMillisecondsSinceEpoch(r.end);
        final ReadingSitting done = await restored.settle(
          r.month,
          index: 0,
          choice: -1,
        );
        expect(done.score, 1);
        expect(done.submitted, r.end);
        expect(s.followDue(done), isFalse);
        expect((await restored.settle(r.month, submit: true)).score, 1);
        now = now.add(const Duration(days: 1));
        expect(s.followDue(done), isTrue);
        final Dialogue f = s.follow(done);
        expect(done.items, isNot(contains(f)));
        await s.select('follow.${done.month}', f, f.answer);
        expect(s.followDue(done), isFalse);
        expect(s.read(done.month)!.score, 1);
        await s.soundCheck(audio);
        final ReadingSitting other = (await s.begin(audio, () => true))!;
        expect(other.form, isNot(done.form));
        await s.settle(other.month, submit: true);
        now = DateTime(2027, 2);
        expect(s.freshForm, isNull);
        expect(prefs.getString('raw'), 'keep');
      },
    );
    test(
      '$level progress survives reopen and late retest moves weekly gate',
      () async {
        final SkillProgress p = SkillProgress(create(level));
        await p.advance(0);
        await p.advance(0);
        expect(SkillProgress(create(level)).stage, 1);
        await p.finish();
        await p.review();
        expect(p.weekly, isFalse);
        now = now.add(const Duration(days: 9));
        expect(p.dueNow, isTrue);
        await p.review();
        expect(p.due, p.today + 1);
        expect(p.weekly, isTrue);
        now = now.add(const Duration(days: 1));
        await p.review();
        expect(p.due, isNull);
      },
    );
  }

  Future<void> mount(WidgetTester t, ReadingStore s) async {
    t.view.physicalSize = const Size(470, 2250);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ReadingEntry(
            s,
            (String v) async => '建议再补充理由',
            audio: () => audio,
          ),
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

  Future<void> pick(WidgetTester t, ReadItem q) async {
    await tap(t, '${"ABCD"[q.answer]}   ${q.options[q.answer]}');
    await tap(t, '提交首答');
    await tap(t, '继续学习');
  }

  testWidgets(
    'listening month requires working media and unlocks cue, retell and next day only after grading',
    (WidgetTester t) async {
      final ReadingStore base = create(CambridgeLevelId.pet);
      final ListeningStore s = ListeningStore(base);
      await mount(t, base);
      await tap(t, '听力月 · 个人挑战');
      await tap(t, '播放试音');
      audio.fail = true;
      await tap(t, '听清了，检查整卷音频');
      expect(s.history, isEmpty);
      expect(find.textContaining('本月机会未使用'), findsOneWidget);
      audio.fail = false;
      await tap(t, '听清了，检查整卷音频');
      await tap(t, '暂不开考');
      expect(s.history, isEmpty);
      await tap(t, '听清了，检查整卷音频');
      await tap(t, '确认开始计时');
      final Dialogue q = s.clips[1];
      expect(find.text(q.evidence), findsNothing);
      await tap(t, '播放整段');
      await tap(t, 'C   By coach');
      await tap(t, '交卷');
      await tap(t, '确认交卷');
      expect(s.current!.score, 1);
      expect(find.text(q.evidence), findsOneWidget);
      await t.tap(find.textContaining('关键句 ·').first);
      await t.pumpAndSettle();
      expect(audio.cuePlayed, isTrue);
      expect(find.text(s.clips[7].evidence), findsNothing);
      await t.pageBack();
      await t.pumpAndSettle();
      now = DateTime(2027);
      await tap(t, '听力月 · 个人挑战');
      await tap(t, '2026-12 · 听力报告');
      await tap(t, '到期复测 · 换场景再听');
      expect(find.text(s.clips[7].ask), findsOneWidget);
    },
  );
  testWidgets(
    'KET learner can resume after the notice, replay the time and revise a message',
    (WidgetTester t) async {
      final ReadingStore base = create(CambridgeLevelId.ket);
      final SkillProgress path = SkillProgress(base);
      await mount(t, base);
      await tap(t, 'KET 专项 · 周末俱乐部');
      await pick(t, path.items.first);
      await t.pageBack();
      await t.pumpAndSettle();
      await tap(t, 'KET 专项 · 周末俱乐部');
      await tap(t, '播放整段');
      await tap(t, 'C   11:00');
      await tap(t, '提交听力首答');
      expect(find.text(dialogues[base.level]![9].evidence), findsOneWidget);
      await tap(t, '继续学习');
      await t.enterText(find.byType(TextField), 'We meet at eleven.');
      await t.pumpAndSettle();
      await tap(t, '保存初稿，检查漏答');
      expect(find.textContaining('初稿待补'), findsOneWidget);
      await t.enterText(
        find.byType(TextField),
        'Meet at eleven at the gate. Bring a helmet.',
      );
      await t.pumpAndSettle();
      for (final String point in clubMessage.points) {
        await tap(t, point);
      }
      await tap(t, '保存修订，挑战新题');
      expect(path.stage, 3);
      expect(path.value('original'), isNot(path.value('revision')));
    },
  );
  testWidgets(
    'PET moves from two recommendations to oral response and an independent four-point email',
    (WidgetTester t) async {
      final ReadingStore base = create(CambridgeLevelId.pet);
      final SkillProgress path = SkillProgress(base);
      await mount(t, base);
      await tap(t, 'PET 专项 · 为朋友推荐活动');
      await pick(t, path.items.first);
      await t.enterText(find.byType(TextField), 'She needs a tutor.');
      await t.pumpAndSettle();
      await tap(t, '我已完成口头表达');
      expect(find.text(activityMail.brief), findsOneWidget);
      await t.enterText(find.byType(TextField), 'I would go to Clay Corner.');
      await t.pumpAndSettle();
      await tap(t, '保存初稿，检查漏答');
      expect(find.textContaining('未找到常见理由'), findsOneWidget);
      await t.enterText(find.byType(TextField), activityMail.example);
      await t.pumpAndSettle();
      for (final String point in activityMail.points) {
        await tap(t, point);
      }
      await tap(t, 'AI 点评修订稿');
      expect(find.text('建议再补充理由'), findsOneWidget);
      await tap(t, '保存修订，挑战新题');
      await pick(t, path.items[1]);
      expect(path.finished, isTrue);
      expect(path.value('spoken'), 'She needs a tutor.');
    },
  );
  testWidgets(
    'FCE unknown meaning goes to review without changing the first attempt',
    (WidgetTester t) async {
      final ReadingStore base = create(CambridgeLevelId.fce);
      final SkillProgress p = SkillProgress(base);
      await p.save('stage', '3');
      await mount(t, base);
      await tap(t, 'FCE 专项 · 城市出行');
      await t.enterText(find.byType(TextField), 'for');
      await t.pumpAndSettle();
      await tap(t, '核对改写');
      expect(find.textContaining('只填写横线'), findsOneWidget);
      await t.enterText(find.byType(TextField), 'often travelled by train for');
      await t.pumpAndSettle();
      await tap(t, '核对改写');
      expect(p.pending, <int>[0]);
      expect(p.value('first0'), 'for');
      await t.enterText(find.byType(TextField).last, 'It describes a period.');
      await t.pumpAndSettle();
      await tap(t, '继续学习');
      expect(find.textContaining('待复核 · 1 条'), findsOneWidget);
    },
  );

  test(
    'listening retries network failures, stops on cancellation, checks integrity and limits retries',
    () async {
      const List<int> bytes = <int>[1, 2, 3];
      final String digest = sha256.convert(bytes).toString();
      final RequestOptions opts = RequestOptions(path: 'clip');
      final DioException timeout = DioException(
        requestOptions: opts,
        type: DioExceptionType.receiveTimeout,
      );
      int calls = 0;
      Future<List<int>> load() async {
        if (++calls < 3) throw timeout;
        return bytes;
      }

      expect(
        await fetchListeningBytes(
          digest,
          load,
          () => false,
          backoff: Duration.zero,
        ),
        bytes,
      );
      expect(calls, 3);
      calls = 0;
      await expectLater(
        fetchListeningBytes(
          digest,
          () async {
            calls++;
            throw timeout;
          },
          () => false,
          backoff: Duration.zero,
        ),
        throwsA(isA<DioException>()),
      );
      expect(calls, 3);
      calls = 0;
      await expectLater(
        fetchListeningBytes(digest, load, () => true),
        throwsStateError,
      );
      expect(calls, 0);
      await expectLater(
        fetchListeningBytes(digest, () async => <int>[2], () => false),
        throwsFormatException,
      );
      await expectLater(
        fetchListeningBytes(
          digest,
          () async {
            calls++;
            throw DioException.badResponse(
              statusCode: 403,
              requestOptions: opts,
              response: Response<void>(requestOptions: opts, statusCode: 403),
            );
          },
          () => false,
          backoff: Duration.zero,
        ),
        throwsA(isA<DioException>()),
      );
      expect(calls, 1);
    },
  );

  testWidgets('device verification isolates and clears only QA progress', (
    WidgetTester t,
  ) async {
    final ReadingStore real = create(CambridgeLevelId.pet);
    await real.saveNote('preserve', 'owned');
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ReadingEntry(
              real,
              (String _) async => '',
              audio: () => audio,
              allowDeviceCheck: true,
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    await tap(t, '真机验收 · 独立记录');
    await tap(t, '听力月 · 个人挑战');
    await tap(t, '播放试音');
    await tap(t, '听清了，检查整卷音频');
    await tap(t, '确认开始计时');
    await t.pageBack();
    await t.pumpAndSettle();
    expect(ListeningStore(real).history, isEmpty);
    expect(find.textContaining('继续听力'), findsOneWidget);
    await tap(t, '结束并清除验收');
    expect(real.note('preserve'), 'owned');
    expect(find.text('真机验收 · 独立记录'), findsNothing);
    expect(
      prefs.getKeys().where(
        (String k) => k.contains('deviceCheck.') && k.contains('.reading.'),
      ),
      isEmpty,
    );
  });
}
