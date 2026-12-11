import 'dart:math';
/// Fixed character states; speech timing comes from the audio playback clock.
enum CoachMotion {
  idle,
  listening,
  thinking,
  speaking,
  encouraging,
  /// Surprise / celebration (atlas playful cell) after a strong follow-read.
  celebrating,
}

enum CoachViseme { closed, open, wide, rounded, teeth }

/// Follow-read score → one-shot atlas pose (intent-driven, not a GIF loop).
///
/// Success / pass → [CoachMotion.celebrating] (surprise).
/// Fail / low score → [CoachMotion.encouraging] (supportive).
CoachMotion coachFollowReadReactionMotion({required bool passed}) {
  return passed ? CoachMotion.celebrating : CoachMotion.encouraging;
}

/// Prefer celebrate on pass or 2–3 stars; otherwise supportive encourage.
CoachMotion coachFollowReadReactionForScore({
  required double score,
  required bool passed,
}) {
  if (passed || score >= 70) return CoachMotion.celebrating;
  return CoachMotion.encouraging;
}

class CoachMouthCue {
  const CoachMouthCue({
    required this.startMs,
    required this.endMs,
    required this.shape,
    this.charStart = -1,
  });
  final int startMs;
  final int endMs;
  final CoachViseme shape;

  /// 该拍在原文里的字符起点，用于把 TTS 的词边界回调对齐到时间轴。
  /// 停顿类 cue 没有对应文字，记为 -1。
  final int charStart;
}

/// Intent → single atlas cell (or mouth cell while speaking).
///
/// Cells (row-major): 0 closed · 1 open · 2 wide · 3 rounded · 4 playful ·
/// 5 blink · 6 listen · 7 think · 8 encourage.
///
/// Coach / dialog FSM owns which [motion] is active (listen while the learner
/// speaks, think while processing, encourage on praise, celebrate on pass,
/// speaking while TTS plays). Non-speech intents hold their pose — no
/// pulse-driven GIF loop. [phase] is kept for API compatibility (stage
/// scale/glow) and ignored here.
int coachAtlasFrame({
  required CoachMotion motion,
  required CoachViseme mouth,
  required double phase,
}) {
  // [phase] reserved for callers that still drive stage pulse/glow.
  assert(phase.isFinite || phase.isNaN);
  switch (motion) {
    case CoachMotion.speaking:
      switch (mouth) {
        case CoachViseme.closed:
          return 0;
        case CoachViseme.open:
          return 1;
        case CoachViseme.wide:
          return 2;
        case CoachViseme.rounded:
          return 3;
        case CoachViseme.teeth:
          return 4;
      }
    case CoachMotion.thinking:
      return 7;
    case CoachMotion.encouraging:
      return 8;
    case CoachMotion.celebrating:
      // Playful / surprise cell — distinct from supportive encourage (8).
      return 4;
    case CoachMotion.listening:
      return 6;
    case CoachMotion.idle:
      return 0;
  }
}

/// Accepts timestamped mouth shapes from TTS/phoneme alignment. It deliberately
/// does not infer synchronization from an idle animation or wall-clock timer.
class CoachAnimationTimeline {
  CoachAnimationTimeline(Iterable<CoachMouthCue> cues)
    : cues = List<CoachMouthCue>.unmodifiable(cues) {
    int previousEnd = 0;
    for (final CoachMouthCue cue in this.cues) {
      if (cue.startMs < previousEnd || cue.endMs <= cue.startMs) {
        throw ArgumentError(
          'Mouth cues must be ordered, non-overlapping and positive.',
        );
      }
      previousEnd = cue.endMs;
    }
  }

  /// Syllable envelope: 词内按音节起落，**词尾回到闭口**。
  ///
  /// 旧实现是 open → wide → rounded 匀速轮转、整句从不停顿，听感上像节拍器，
  /// 这是"数字人在机械念稿"的主要来源。真实说话有三个特征必须复现：
  ///
  /// 1. 单音节不是恒定的张口幅度，长音节内部会有 1↔2 档的小幅波动；
  /// 2. 词与词之间有一个很短（约 70–120ms）的闭口，这是断句的自然 cue；
  /// 3. 标点后的停顿更长、中文按整句读（逐字闭口会读成咀嚼）。
  ///
  /// 时长仍只按字数估（没有真实音频时钟时无法更准），音节切分来自文本：
  /// 拉丁词按元音组计音节，汉字连续段整体计音节。抖动按文本哈希固定，
  /// 便于测试复现同一串 cue。
  factory CoachAnimationTimeline.estimate(String text, Duration duration) {
    final int totalMs = duration.inMilliseconds.clamp(400, 20000);
    final List<_SpeechWord> words = _segmentSpeech(text.trim());
    if (words.isEmpty) {
      return CoachAnimationTimeline(<CoachMouthCue>[
        CoachMouthCue(startMs: 0, endMs: totalMs, shape: CoachViseme.open),
      ]);
    }

    final Random jitter = Random(text.trim().hashCode);
    // 先把音节与停顿折算成"时长单位"，再统一缩放到目标总时长。
    final List<_CueSpec> specs = <_CueSpec>[];
    for (int w = 0; w < words.length; w++) {
      final _SpeechWord word = words[w];
      for (int s = 0; s < word.syllables; s++) {
        final CoachViseme shape;
        // Hit wide often: level-2 mouth frames are the only ones with a
        // readable jaw drop on current assets. Reserve rounded for endings.
        if (s == 0 && word.syllables >= 2) {
          shape = CoachViseme.wide;
        } else if (s == word.syllables - 1 && word.syllables >= 2) {
          shape = CoachViseme.rounded;
        } else if (word.syllables == 1) {
          // Single-syllable (incl. most CJK beats): alternate open/wide.
          shape = (w + s).isEven ? CoachViseme.wide : CoachViseme.open;
        } else {
          shape = s.isEven ? CoachViseme.wide : CoachViseme.open;
        }
        specs.add(
          _CueSpec(
            units:
                word.unitPerSyllable * (1 + (jitter.nextDouble() - .5) * .16),
            shape: shape,
            charStart: word.charStart + _syllableCharOffset(word, s),
          ),
        );
      }
      if (w < words.length - 1) {
        // 标点才真正闭嘴。词与词之间只收到半开，避免每两个字整张嘴砸上。
        final bool breath = word.pauseAfter;
        final double gapUnits = breath ? .42 : .08;
        specs.add(
          _CueSpec(
            units: gapUnits * (1 + jitter.nextDouble() * .25),
            shape: breath ? CoachViseme.closed : CoachViseme.rounded,
          ),
        );
      }
    }
    final double totalUnits = specs.fold<double>(
      0,
      (double sum, _CueSpec spec) => sum + spec.units,
    );
    final double msPerUnit = totalMs / (totalUnits <= 0 ? 1 : totalUnits);

    final List<CoachMouthCue> cues = <CoachMouthCue>[];
    int cursor = 0;
    for (final _CueSpec spec in specs) {
      if (cursor >= totalMs) {
        break;
      }
      final int minMs = spec.shape == CoachViseme.closed ? 70 : 55;
      final int span = (spec.units * msPerUnit).round().clamp(minMs, totalMs);
      int remaining = span;
      int start = cursor;
      int chunkIndex = 0;
      // 超过 300ms 的片段会变成"定格张嘴"，拆成 1↔2 档交替的小幅波动。
      while (remaining > 0 && start < totalMs) {
        final int chunk = remaining > 300 ? 260 : remaining;
        final int end = (start + chunk).clamp(start + 1, totalMs);
        CoachViseme shape = spec.shape;
        if (spec.shape != CoachViseme.closed && chunkIndex > 0) {
          shape = chunkIndex.isEven ? CoachViseme.wide : CoachViseme.open;
        }
        cues.add(
          CoachMouthCue(
            startMs: start,
            endMs: end,
            shape: shape,
            charStart: spec.charStart,
          ),
        );
        remaining -= end - start;
        start = end;
        chunkIndex++;
        if (end >= totalMs) {
          break;
        }
      }
      cursor = start;
    }
    if (cues.isEmpty) {
      cues.add(
        CoachMouthCue(startMs: 0, endMs: totalMs, shape: CoachViseme.open),
      );
    } else if (cues.last.endMs < totalMs) {
      // 句尾收在闭口，避免最后半拍定格在张嘴被截断。
      cues.add(
        CoachMouthCue(
          startMs: cues.last.endMs,
          endMs: totalMs,
          shape: CoachViseme.closed,
        ),
      );
    }
    if (cues.last.shape != CoachViseme.closed &&
        cues.last.endMs - cues.last.startMs > 120) {
      final CoachMouthCue last = cues.removeLast();
      final int split = last.endMs - 90;
      cues.add(
        CoachMouthCue(
          startMs: last.startMs,
          endMs: split,
          shape: last.shape,
          charStart: last.charStart,
        ),
      );
      cues.add(
        CoachMouthCue(
          startMs: split,
          endMs: last.endMs,
          shape: CoachViseme.closed,
        ),
      );
    }
    return CoachAnimationTimeline(cues);
  }

  final List<CoachMouthCue> cues;

  /// 端上墙钟与真实说话进度之间的偏差：真实时间 ≈ 墙钟 + skew。
  int _skewMs = 0;
  int get skewMs => _skewMs;

  /// 原文某个字符位置应该对应哪一拍。
  ///
  /// 本地 TTS 的进度回调只给"读到了第几个字"，不给音频时间；用它查出这一拍
  /// 在估计时间轴上的起点，就能把整条轴钉回真实语速。
  int? msForTextOffset(int offset) {
    int? best;
    for (final CoachMouthCue cue in cues) {
      if (cue.charStart < 0 || cue.charStart > offset) {
        continue;
      }
      best = cue.startMs;
    }
    return best;
  }

  /// 用一次真实进度纠正时间轴。
  ///
  /// [actualMs] 为真实位置（本地 TTS 用词边界换算，远端音频用播放位置），
  /// [elapsedMs] 为端上从开播到现在的墙钟。单次纠正限制在 ±1.2s，
  /// 防止个别回调乱序把整条轴拉飞。
  bool resync({required int actualMs, required int elapsedMs}) {
    final int correction = (actualMs - elapsedMs).clamp(-1200, 1200);
    if (correction.abs() < 40) {
      return false; // 抖动小于一拍，不值得跳
    }
    _skewMs = correction;
    return true;
  }

  CoachViseme mouthAt(Duration audioPosition, {required bool playing}) {
    if (!playing || audioPosition.isNegative) return CoachViseme.closed;
    final int ms = max(0, audioPosition.inMilliseconds + _skewMs);
    for (final CoachMouthCue cue in cues) {
      if (ms < cue.startMs) break;
      if (ms < cue.endMs) return cue.shape;
    }
    return CoachViseme.closed;
  }
}

/// Pulse/phase fallback when no text timeline is wired (e.g. reply audio).
///
/// Maps stage pulse 0..1 across open → wide → rounded — never closed.
CoachViseme coachApproxSpeakingMouth(double phase) {
  const List<CoachViseme> shapes = <CoachViseme>[
    CoachViseme.open,
    CoachViseme.wide,
    CoachViseme.rounded,
  ];
  final double t = phase.isNaN ? 0.0 : phase.clamp(0.0, 1.0);
  final int idx = (t * shapes.length).floor().clamp(0, shapes.length - 1);
  return shapes[idx];
}

/// 说话文本切分出的一个"词"，只用来分配口型时长。
///
/// 拉丁词按元音组数音节；汉字连续段整体成词（逐字切会读出咀嚼感）；
/// 数字按两位一节。[pauseAfter] 表示这个词后面跟着标点。
class _SpeechWord {
  _SpeechWord({
    required this.syllables,
    required this.unitPerSyllable,
    this.charStart = 0,
    this.charLength = 0,
  });

  final int syllables;
  final double unitPerSyllable;
  final int charStart;
  final int charLength;
  bool pauseAfter = false;

  double get units => syllables * unitPerSyllable;
}

/// 一个待排布的口型片段（音节或停顿），单位是"音长单位"。
class _CueSpec {
  const _CueSpec({required this.units, required this.shape, this.charStart = -1});

  final double units;
  final CoachViseme shape;
  final int charStart;
}

final RegExp _latinChar = RegExp('[A-Za-z]');
final RegExp _digitChar = RegExp(r'\d');
final RegExp _cjkChar = RegExp(r'[\u4e00-\u9fff]');
final RegExp _latinVowelGroup = RegExp('[aeiouy]+');
final RegExp _latinTrailingVowel = RegExp(r'[aeiouy]e$');
const String _pauseChars = '.!?;:,。！？；：，、…—\n';

/// 扫描文本：拉丁词、数字串、汉字连续段、以及标点。
///
/// 标点不占音长，只给前一个词打上 `pauseAfter`，由排布阶段折成更长的闭口。
List<_SpeechWord> _segmentSpeech(String text) {
  final List<_SpeechWord> words = <_SpeechWord>[];
  int i = 0;
  while (i < text.length) {
    final String ch = text[i];
    if (_latinChar.hasMatch(ch) || ch == "'") {
      int j = i;
      while (j < text.length &&
          (_latinChar.hasMatch(text[j]) || text[j] == "'")) {
        j++;
      }
      words.add(
        _SpeechWord(
          syllables: _latinSyllables(text.substring(i, j)),
          unitPerSyllable: 1,
          charStart: i,
          charLength: j - i,
        ),
      );
      i = j;
      continue;
    }
    if (_digitChar.hasMatch(ch)) {
      int j = i;
      while (j < text.length && _digitChar.hasMatch(text[j])) {
        j++;
      }
      words.add(
        _SpeechWord(
          syllables: (j - i + 1) ~/ 2,
          unitPerSyllable: 1,
          charStart: i,
          charLength: j - i,
        ),
      );
      i = j;
      continue;
    }
    if (_cjkChar.hasMatch(ch)) {
      int j = i;
      while (j < text.length && _cjkChar.hasMatch(text[j])) {
        j++;
      }
      // 按一句气口切，不要每两个字就闭一次嘴。两字一闭会把整张脸打成一跳一跳。
      int start = i;
      while (start < j) {
        final int size = j - start >= 6 ? 6 : (j - start);
        words.add(
          _SpeechWord(
            syllables: size >= 4 ? 2 : 1,
            unitPerSyllable: 1.25 * (size >= 4 ? size / 2 : size),
            charStart: start,
            charLength: size,
          ),
        );
        start += size;
      }
      i = j;
      continue;
    }
    if (_pauseChars.contains(ch) && words.isNotEmpty) {
      words.last.pauseAfter = true;
    }
    i++;
  }
  return words;
}

int _syllableCharOffset(_SpeechWord word, int index) {
  if (word.syllables <= 1 || word.charLength <= 0) {
    return 0;
  }
  final int per = word.charLength ~/ word.syllables;
  return (index * per).clamp(0, word.charLength - 1);
}

int _latinSyllables(String word) {
  final String lower = word.toLowerCase();
  int count = _latinVowelGroup.allMatches(lower).length;
  if (count > 1 && lower.length > 3 && !_latinTrailingVowel.hasMatch(lower)) {
    // 末尾哑音 e（如 "time"、"make"）不单独成音节。
    count -= 1;
  }
  return count < 1 ? 1 : count;
}
