/// Boss 口语挑战（中译英）的作答闭环状态机。
///
/// 三条产品口径（2026-12-09 确认）：
/// 1. 第一遍给「提示」按钮，点了只出结构/关键词，不给整句；
/// 2. 第二遍强制作答——不给跳过，只能作答或用提示；
/// 3. 第三遍默认把规范表达亮出来，同时允许跳过。
///
/// 判分沿用伴读的两级口径（语义要点 + 表达形式）：
/// - 中文作答扣点数（默认 2 分），语法小错不扣分；
/// - 只有「语义对、形式有误」才进跟读/回填，避免把答错的人也塞进句库。
///
/// 本文件是纯函数 + 不可变状态，方便单测，不依赖 Flutter。
library;

/// 语义要点判定。
enum BossMeaning { correct, partial, wrong }

/// 表达形式判定。
enum BossForm { ok, minorError, heavyError }

/// 本轮作答来源。
enum BossAnswerKind { english, chinese, empty }

/// 一轮挑战的阶段。
enum BossPhase {
  /// 题目已给出，等第一遍作答。
  answering,

  /// 已亮出规范表达，等孩子选择跟读收藏或跳过。
  revealed,

  /// 本轮结束（收藏完成或跳过）。
  done,
}

/// 判分结果，由判题器（本地规则或伴读接口）产出。
class BossGrade {
  const BossGrade({
    required this.meaning,
    required this.form,
    this.kind = BossAnswerKind.english,
    this.errorTags = const <String>[],
    this.corrected,
  });

  /// 中文作答：语义按是否说到要点判，形式一律记 heavy（因为不是英文）。
  factory BossGrade.chinese({required bool meaningOk}) => BossGrade(
        meaning: meaningOk ? BossMeaning.correct : BossMeaning.wrong,
        form: BossForm.heavyError,
        kind: BossAnswerKind.chinese,
        errorTags: const <String>['spoke_chinese'],
      );

  final BossMeaning meaning;
  final BossForm form;
  final BossAnswerKind kind;
  final List<String> errorTags;

  /// 判题器给出的最小修正后的英文（没有则为空）。
  final String? corrected;

  bool get meaningOk => meaning == BossMeaning.correct;

  bool get formOk => form == BossForm.ok;

  /// 语义对但形式有误：值得回填并跟读。
  bool get needsReadback => meaningOk && !formOk;

  /// 完全正确。
  bool get isClean => meaningOk && formOk;
}

/// 一次挑战的静态素材。
class BossSpeakTurn {
  const BossSpeakTurn({
    required this.turnId,
    required this.promptZh,
    required this.modelSentence,
    this.targetWord = '',
    this.hintCue = '',
    this.keyPhrases = const <String>[],
  });

  final String turnId;

  /// 中文需求，例：「用 benefit 说：每天读书对你很有好处。」
  final String promptZh;

  /// 规范表达，第三遍默认亮出的那句。
  final String modelSentence;

  /// 当天学过的目标词。
  final String targetWord;

  /// 提示按钮展示的结构线索，例：「benefit from + 名词」。
  final String hintCue;

  /// 语块关键词，提示时一并给出。
  final List<String> keyPhrases;
}

/// 规则参数，集中放这里方便调。
class BossSpeakRules {
  const BossSpeakRules({
    this.maxAttempts = 3,
    this.hintBeforeAttempt = 1,
    this.forcedFromAttempt = 2,
    this.revealAtAttempt = 3,
    this.chinesePenalty = 2,
  });

  /// 最多三遍。
  final int maxAttempts;

  /// 第几遍起可以点提示（第一遍就能点）。
  final int hintBeforeAttempt;

  /// 第几遍起禁止跳过。
  final int forcedFromAttempt;

  /// 第几遍默认亮出规范表达。
  final int revealAtAttempt;

  /// 中文作答扣的点数；语法小错不扣。
  final int chinesePenalty;
}

/// 不可变状态。
class BossSpeakState {
  const BossSpeakState({
    required this.turn,
    required this.rules,
    required this.phase,
    required this.attempt,
    required this.hintUsed,
    required this.penalty,
    this.grade,
    this.revealPending = false,
    this.savedToBook = false,
    this.recordedError = false,
    this.skipped = false,
  });

  final BossSpeakTurn turn;
  final BossSpeakRules rules;
  final BossPhase phase;

  /// 当前是第几遍（1 起）。
  final int attempt;
  final bool hintUsed;

  /// 累计扣点。
  final int penalty;
  final BossGrade? grade;

  /// 走完三遍但仍未答对，进入「默认亮答案」。
  final bool revealPending;
  final bool savedToBook;
  final bool recordedError;
  final bool skipped;

  bool get canHint => phase == BossPhase.answering && attempt >= rules.hintBeforeAttempt;

  /// 第二遍起不给跳过；第三遍亮答案后可以跳过。
  bool get canSkip => phase == BossPhase.revealed || (phase == BossPhase.answering && attempt < rules.forcedFromAttempt);

  bool get isForced => phase == BossPhase.answering && attempt >= rules.forcedFromAttempt;

  bool get finished => phase == BossPhase.done;

  /// 需要回填的规范句（收藏到句库）。
  String? get sentenceToSave {
    final BossGrade? g = grade;
    if (g == null) return null;
    if (!g.isClean && !g.needsReadback) return null;
    final String corrected = (g.corrected ?? '').trim();
    return corrected.isNotEmpty ? corrected : turn.modelSentence;
  }

  /// 需要记录的错句（错误表达 + 标准说法）。
  bool get shouldRecordError =>
      grade != null && (!grade!.isClean || grade!.kind == BossAnswerKind.chinese);

  BossSpeakState copyWith({
    BossPhase? phase,
    int? attempt,
    bool? hintUsed,
    int? penalty,
    BossGrade? grade,
    bool? revealPending,
    bool? savedToBook,
    bool? recordedError,
    bool? skipped,
  }) {
    return BossSpeakState(
      turn: turn,
      rules: rules,
      phase: phase ?? this.phase,
      attempt: attempt ?? this.attempt,
      hintUsed: hintUsed ?? this.hintUsed,
      penalty: penalty ?? this.penalty,
      grade: grade ?? this.grade,
      revealPending: revealPending ?? this.revealPending,
      savedToBook: savedToBook ?? this.savedToBook,
      recordedError: recordedError ?? this.recordedError,
      skipped: skipped ?? this.skipped,
    );
  }
}

/// 闭环控制器：纯状态迁移，UI 只负责把动作转成调用。
class BossSpeakLoop {
  BossSpeakLoop({
    required BossSpeakTurn turn,
    BossSpeakRules rules = const BossSpeakRules(),
  }) : _state = BossSpeakState(
          turn: turn,
          rules: rules,
          phase: BossPhase.answering,
          attempt: 1,
          hintUsed: false,
          penalty: 0,
        );

  BossSpeakState _state;

  BossSpeakState get state => _state;

  /// 点「提示」：只亮结构线索，不亮整句。
  BossSpeakState requestHint() {
    final BossSpeakState s = state;
    if (!s.canHint) return s;
    _state = s.copyWith(hintUsed: true);
    return _state;
  }

  /// 提交一次作答。
  BossSpeakState submit(BossGrade grade) {
    final BossSpeakState s = state;
    if (s.phase != BossPhase.answering) return s;

    final int penalty = s.penalty +
        (grade.kind == BossAnswerKind.chinese ? s.rules.chinesePenalty : 0);

    if (grade.isClean) {
      return _state = s.copyWith(
        phase: BossPhase.revealed,
        grade: grade,
        penalty: penalty,
      );
    }

    // 语义对、形式有误：给规范句，进入跟读/回填。
    if (grade.needsReadback) {
      return _state = s.copyWith(
        phase: BossPhase.revealed,
        grade: grade,
        penalty: penalty,
      );
    }

    // 还不达标：能再答就再答，答满遍数就默认亮答案。
    if (s.attempt < s.rules.maxAttempts) {
      return _state = s.copyWith(
        attempt: s.attempt + 1,
        grade: grade,
        penalty: penalty,
        hintUsed: s.hintUsed,
      );
    }
    return _state = s.copyWith(
      phase: BossPhase.revealed,
      grade: grade,
      penalty: penalty,
      revealPending: true,
    );
  }

  /// 跳过：第二遍不允许；其它情况结束本轮。
  BossSpeakState skip() {
    final BossSpeakState s = state;
    if (!s.canSkip) return s;
    return _state = s.copyWith(phase: BossPhase.done, skipped: true);
  }

  /// 收藏规范句到句库。
  BossSpeakState saveSentence() {
    final BossSpeakState s = state;
    if (s.phase != BossPhase.revealed || s.sentenceToSave == null) return s;
    return _state = s.copyWith(savedToBook: true);
  }

  /// 记录本次错误表达。
  BossSpeakState recordError() {
    final BossSpeakState s = state;
    if (s.phase != BossPhase.revealed || !s.shouldRecordError) return s;
    return _state = s.copyWith(recordedError: true);
  }

  /// 收尾（收藏后可调用），进入下一轮。
  BossSpeakState finish() {
    final BossSpeakState s = state;
    if (s.phase != BossPhase.revealed) return s;
    return _state = s.copyWith(phase: BossPhase.done);
  }
}
