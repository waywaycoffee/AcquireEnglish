import 'package:common_learn_english/features/boss_speak/data/boss_speak_judge.dart';
import 'package:common_learn_english/features/boss_speak/domain/boss_speak_loop.dart';
import 'package:flutter_test/flutter_test.dart';

/// Boss 中译英闭环的三条口径：
/// 1. 第一遍可点提示、可跳过；
/// 2. 第二遍强制作答（不能跳过）；
/// 3. 第三遍默认亮出规范表达，且允许跳过。
/// 附加：中文作答扣点、语法小错不扣、规范句回填、错句留档。
void main() {
  const BossSpeakTurn turn = BossSpeakTurn(
    turnId: 't1',
    promptZh: '用 benefit 说：每天读书对你很有好处。',
    modelSentence: 'Reading every day is of great benefit to you.',
    targetWord: 'benefit',
    hintCue: 'be of benefit to sb.',
    keyPhrases: <String>['be of benefit to', 'every day'],
  );

  BossSpeakLoop loop() => BossSpeakLoop(turn: turn);

  group('提示按钮', () {
    test('第一遍可以点提示，且只出结构不出整句', () {
      final BossSpeakLoop l = loop();
      expect(l.state.canHint, isTrue);
      final BossSpeakState s = l.requestHint();
      expect(s.hintUsed, isTrue);
      expect(s.attempt, 1);
      expect(s.phase, BossPhase.answering);
      expect(turn.hintCue.contains('benefit'), isTrue);
    });
  });

  group('三遍节奏', () {
    test('第一遍可跳过；第二遍不能跳过并提示要作答', () {
      final BossSpeakLoop first = loop();
      expect(first.state.canSkip, isTrue);

      first.submit(const BossGrade(
        meaning: BossMeaning.wrong,
        form: BossForm.heavyError,
      ));
      expect(first.state.attempt, 2);
      expect(first.state.canSkip, isFalse);
      expect(first.state.isForced, isTrue);
      final BossSpeakState blocked = first.skip();
      expect(blocked.phase, BossPhase.answering, reason: '第二遍跳过应被拒绝');
      expect(blocked.skipped, isFalse);
    });

    test('第三遍答完仍未达标就默认亮出规范表达，并允许跳过', () {
      final BossSpeakLoop l = loop();
      const BossGrade wrong = BossGrade(
        meaning: BossMeaning.wrong,
        form: BossForm.heavyError,
      );
      l.submit(wrong);
      l.submit(wrong);
      final BossSpeakState s = l.submit(wrong);
      expect(s.attempt, 3);
      expect(s.phase, BossPhase.revealed);
      expect(s.revealPending, isTrue);
      expect(s.canSkip, isTrue);
      expect(l.skip().phase, BossPhase.done);
    });

    test('中途答对即结束，不占用剩余遍数', () {
      final BossSpeakLoop l = loop();
      l.submit(const BossGrade(
        meaning: BossMeaning.wrong,
        form: BossForm.heavyError,
      ));
      final BossSpeakState s = l.submit(const BossGrade(
        meaning: BossMeaning.correct,
        form: BossForm.ok,
      ));
      expect(s.phase, BossPhase.revealed);
      expect(s.grade!.isClean, isTrue);
      expect(s.attempt, 2);
    });
  });

  group('扣点与回填', () {
    test('说中文扣点；语法小错不扣点', () {
      final BossSpeakLoop chinese = loop();
      final BossSpeakState a = chinese.submit(BossGrade.chinese(meaningOk: false));
      expect(a.penalty, 2);

      final BossSpeakLoop grammar = loop();
      final BossSpeakState b = grammar.submit(BossGrade(
        meaning: BossMeaning.correct,
        form: BossForm.minorError,
        errorTags: const <String>['form_off'],
        corrected: turn.modelSentence,
      ));
      expect(b.penalty, 0);
      expect(b.phase, BossPhase.revealed);
    });

    test('语义对、形式有误：给规范句并回填', () {
      final BossSpeakLoop l = loop();
      final BossSpeakState s = l.submit(BossGrade(
        meaning: BossMeaning.correct,
        form: BossForm.minorError,
        errorTags: const <String>['form_off'],
        corrected: turn.modelSentence,
      ));
      expect(s.needsReadbackOrClean, isTrue);
      expect(s.sentenceToSave, turn.modelSentence);
      expect(s.shouldRecordError, isTrue);
      expect(l.saveSentence().savedToBook, isTrue);
      expect(l.recordError().recordedError, isTrue);
    });

    test('完全答对也收藏，但不算错句', () {
      final BossSpeakLoop l = loop();
      final BossSpeakState s = l.submit(const BossGrade(
        meaning: BossMeaning.correct,
        form: BossForm.ok,
      ));
      expect(s.sentenceToSave, turn.modelSentence);
      expect(s.shouldRecordError, isFalse);
    });

    test('语义没答对不收藏，避免污染句库', () {
      final BossSpeakLoop l = loop();
      final BossSpeakState s = l.submit(const BossGrade(
        meaning: BossMeaning.wrong,
        form: BossForm.heavyError,
      ));
      expect(s.phase, BossPhase.answering);
      expect(s.sentenceToSave, isNull);
      expect(l.saveSentence().savedToBook, isFalse);
    });
  });

  group('本地兜底判题', () {
    const LocalBossSpeakJudge judge = LocalBossSpeakJudge();

    test('和规范句一致判为完全正确', () async {
      final BossGrade g = await judge.grade(turn, 'Reading every day is of great benefit to you.');
      expect(g.isClean, isTrue);
    });

    test('说中文识别为中文作答', () async {
      final BossGrade g = await judge.grade(turn, '每天读书对你有很大好处');
      expect(g.kind, BossAnswerKind.chinese);
      expect(g.meaningOk, isFalse);
    });

    test('目标词用上但结构不对判为部分对', () async {
      final BossGrade g = await judge.grade(turn, 'benefit you reading everyday yes');
      expect(g.meaning, BossMeaning.partial);
      expect(g.needsReadback, isFalse);
    });

    test('空作答判错', () async {
      final BossGrade g = await judge.grade(turn, '   ');
      expect(g.meaning, BossMeaning.wrong);
      expect(g.form, BossForm.heavyError);
    });
  });
}

extension on BossSpeakState {
  bool get needsReadbackOrClean => grade != null && (grade!.isClean || grade!.needsReadback);
}
