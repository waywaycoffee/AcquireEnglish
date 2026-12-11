// Boss 中译英闭环的自检脚本（纯 Dart，不依赖 Flutter 运行时）。
// 运行：dart run tool/boss_speak_check.dart
//
// 覆盖三条产品口径：提示按钮、第二遍强制、第三遍默认亮答案可跳过；
// 以及扣点规则与回填条件。
// ignore_for_file: avoid_print, avoid_relative_lib_imports
import '../lib/features/boss_speak/data/boss_speak_judge.dart';
import '../lib/features/boss_speak/domain/boss_speak_loop.dart';

int _failed = 0;
int _passed = 0;

void _check(String name, bool ok, [String extra = '']) {
  if (ok) {
    _passed++;
  } else {
    _failed++;
    print('FAIL $name $extra');
  }
}

const BossSpeakTurn turn = BossSpeakTurn(
  turnId: 't1',
  promptZh: '用 benefit 说：每天读书对你很有好处。',
  modelSentence: 'Reading every day is of great benefit to you.',
  targetWord: 'benefit',
  hintCue: 'be of benefit to sb.',
  keyPhrases: <String>['be of benefit to', 'every day'],
);

const BossGrade wrong = BossGrade(meaning: BossMeaning.wrong, form: BossForm.heavyError);

Future<void> main() async {
  // 1. 第一遍可点提示，只出结构
  final BossSpeakLoop l1 = BossSpeakLoop(turn: turn);
  _check('第一遍可点提示', l1.state.canHint);
  final BossSpeakState hinted = l1.requestHint();
  _check('提示后仍停在第 1 遍', hinted.attempt == 1 && hinted.phase == BossPhase.answering);
  _check('提示不亮整句', hinted.sentenceToSave == null);

  // 2. 第一遍可跳过，第二遍不可跳过
  _check('第一遍可跳过', BossSpeakLoop(turn: turn).state.canSkip);
  l1.submit(wrong);
  _check('提交后进入第 2 遍', l1.state.attempt == 2);
  _check('第二遍强制作答', l1.state.isForced && !l1.state.canSkip);
  _check('第二遍跳过被拒绝', l1.skip().phase == BossPhase.answering);

  // 3. 第三遍默认亮答案且可跳过
  l1.submit(wrong);
  final BossSpeakState third = l1.submit(wrong);
  _check('第三遍默认亮答案', third.phase == BossPhase.revealed && third.revealPending);
  _check('亮答案后可跳过', third.canSkip && l1.skip().phase == BossPhase.done);

  // 4. 中途答对立刻收束
  final BossSpeakLoop l2 = BossSpeakLoop(turn: turn)..submit(wrong);
  final BossSpeakState clean = l2.submit(
    const BossGrade(meaning: BossMeaning.correct, form: BossForm.ok),
  );
  _check('第二遍答对即结束', clean.phase == BossPhase.revealed && clean.grade!.isClean);

  // 5. 扣点：中文扣 2，语法小错不扣
  _check('说中文扣 2 点',
      BossSpeakLoop(turn: turn).submit(BossGrade.chinese(meaningOk: false)).penalty == 2);
  final BossSpeakState grammarErr = BossSpeakLoop(turn: turn).submit(
    BossGrade(
      meaning: BossMeaning.correct,
      form: BossForm.minorError,
      errorTags: const <String>['form_off'],
      corrected: turn.modelSentence,
    ),
  );
  _check('语法小错不扣点', grammarErr.penalty == 0);
  _check('语义对形式错要回填', grammarErr.sentenceToSave == turn.modelSentence);
  _check('语义对形式错记错句', grammarErr.shouldRecordError);

  // 6. 语义没答对不污染句库
  final BossSpeakLoop l3 = BossSpeakLoop(turn: turn);
  final BossSpeakState stillAsking = l3.submit(wrong);
  _check('答错不收藏', stillAsking.sentenceToSave == null && !l3.saveSentence().savedToBook);

  // 7. 本地兜底判题
  const LocalBossSpeakJudge judge = LocalBossSpeakJudge();
  _check('照抄规范句判对',
      (await judge.grade(turn, turn.modelSentence)).isClean);
  _check('中文作答识别为中文',
      (await judge.grade(turn, '每天读书对你有很大好处')).kind == BossAnswerKind.chinese);
  _check('中文作答不满分',
      !(await judge.grade(turn, '每天读书对你有很大好处')).meaningOk);
  final BossGrade partial = await judge.grade(turn, 'benefit you reading everyday yes');
  _check('用上目标词但结构错判部分对', partial.meaning == BossMeaning.partial);
  _check('空作答判错', (await judge.grade(turn, '  ')).meaning == BossMeaning.wrong);

  print('passed=$_passed failed=$_failed');
  if (_failed > 0) {
    throw StateError('boss_speak_check failed');
  }
}
