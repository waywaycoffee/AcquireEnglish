import '../../digital_human/domain/coach_animation_timeline.dart';

/// Local voice intents for 伴读 hold-to-talk (ASR → map → teach FSM).
///
/// Parsing is on-device and keyword-based; ASR itself stays on ECS
/// (`POST /api/learn-loop/tutor/asr`).
enum CompanionVoiceIntent {
  /// 停止 / 别讲了 — end proactive teach and resume media.
  stopTeach,

  /// 懂了 / 知道了 / 明白了 — same resume path as [stopTeach].
  understood,

  /// 不会 / 什么意思 / 不懂 — ask for another explanation turn.
  askExplain,

  /// 再讲一遍 / 再说一次 — repeat the last teach beat.
  repeat,

  /// 继续 / 接着讲 — keep going / next point.
  continueLearn,

  /// No short-phrase match; forward utterance to tutor ask.
  unknown,
}

extension CompanionVoiceIntentX on CompanionVoiceIntent {
  /// Ends the 伴学 teach sheet and should resume video/reading.
  bool get endsTeachSession =>
      this == CompanionVoiceIntent.stopTeach ||
      this == CompanionVoiceIntent.understood;

  String get apiWire => switch (this) {
        CompanionVoiceIntent.stopTeach => 'stop_teach',
        CompanionVoiceIntent.understood => 'understood',
        CompanionVoiceIntent.askExplain => 'ask_explain',
        CompanionVoiceIntent.repeat => 'repeat',
        CompanionVoiceIntent.continueLearn => 'continue_learn',
        CompanionVoiceIntent.unknown => 'unknown',
      };

  /// Expression cell for cartoon CoachMotion atlas frames.
  CoachMotion get expressionMotion => switch (this) {
        CompanionVoiceIntent.stopTeach => CoachMotion.idle,
        CompanionVoiceIntent.understood => CoachMotion.encouraging,
        CompanionVoiceIntent.askExplain => CoachMotion.thinking,
        CompanionVoiceIntent.repeat => CoachMotion.speaking,
        CompanionVoiceIntent.continueLearn => CoachMotion.speaking,
        CompanionVoiceIntent.unknown => CoachMotion.listening,
      };

  /// Optional rewrite before `tutor/ask` when intent is local, not free chat.
  String? get teachPromptOverride => switch (this) {
        CompanionVoiceIntent.askExplain =>
          '我还不太懂，请再解释一下刚才的重点词汇和用法，简明一点。',
        CompanionVoiceIntent.repeat => '请再讲一遍刚才的知识要点，简明一点。',
        CompanionVoiceIntent.continueLearn => '好的，请继续讲下一个要点。',
        _ => null,
      };
}

final RegExp _stopTeachRe = RegExp(
  r'(停止|停一下|别讲了|好了停止|结束讲解|stop(\s+please)?|enough)',
  caseSensitive: false,
);

final RegExp _understoodRe = RegExp(
  r'(懂了|知道了|明白了|可以了|got\s*it|understood|i\s*see)',
  caseSensitive: false,
);

final RegExp _askExplainRe = RegExp(
  r"(不会|不懂|什么意思|啥意思|讲解一下|解释一下|why|what\s+does|don'?t\s+understand|do\s+not\s+understand)",
  caseSensitive: false,
);

final RegExp _repeatRe = RegExp(
  r'(再讲一遍|再说一遍|再说一次|重复|再讲一次|again|repeat|one\s+more\s+time)',
  caseSensitive: false,
);

final RegExp _continueRe = RegExp(
  r'(继续|接着讲|往下讲|下一(个|点)|go\s+on|continue|next)',
  caseSensitive: false,
);

String _compactUtterance(String raw) {
  return raw
      .trim()
      .replaceAll(RegExp(r'[\s。.！!？?，,、；;：:…~～]+'), '')
      .toLowerCase();
}

/// Parse a short Chinese/English ASR utterance into a companion voice intent.
///
/// Only short turns (≤ 32 chars after trim, or ≤ 24 compact) are mapped so
/// longer questions still go to the tutor as [CompanionVoiceIntent.unknown].
CompanionVoiceIntent parseCompanionVoiceIntent(String raw) {
  final String text = raw.trim();
  if (text.isEmpty) return CompanionVoiceIntent.unknown;

  final String compact = _compactUtterance(text);
  if (compact.isEmpty) return CompanionVoiceIntent.unknown;

  // Prefer exact / near-exact short phrases first.
  const Set<String> stopExact = <String>{
    '停止',
    '停一下',
    '别讲了',
    '结束讲解',
    '好了停止',
    'stop',
    'stopplease',
    'enough',
  };
  const Set<String> understoodExact = <String>{
    '懂了',
    '知道了',
    '明白了',
    '可以了',
    '好的懂了',
    '嗯懂了',
    'ok懂了',
    'ok',
    'okay',
    'gotit',
    'understood',
    'isee',
  };
  const Set<String> askExact = <String>{
    '不会',
    '不懂',
    '什么意思',
    '啥意思',
    '讲解一下',
    '解释一下',
    'why',
  };
  const Set<String> repeatExact = <String>{
    '再讲一遍',
    '再说一遍',
    '再说一次',
    '再讲一次',
    '重复',
    'again',
    'repeat',
    'onemoretime',
  };
  const Set<String> continueExact = <String>{
    '继续',
    '接着讲',
    '往下讲',
    '下一个',
    '下一点',
    'goon',
    'continue',
    'next',
  };

  if (stopExact.contains(compact)) return CompanionVoiceIntent.stopTeach;
  if (understoodExact.contains(compact)) return CompanionVoiceIntent.understood;
  if (askExact.contains(compact)) return CompanionVoiceIntent.askExplain;
  if (repeatExact.contains(compact)) return CompanionVoiceIntent.repeat;
  if (continueExact.contains(compact)) return CompanionVoiceIntent.continueLearn;

  // Regex path only for short commands with light filler — longer free
  // questions (e.g.「我不懂这句话的语法…」) stay unknown → tutor/ask.
  if (compact.length > 12) return CompanionVoiceIntent.unknown;

  if (_stopTeachRe.hasMatch(text) || _stopTeachRe.hasMatch(compact)) {
    return CompanionVoiceIntent.stopTeach;
  }
  if (_understoodRe.hasMatch(text) || _understoodRe.hasMatch(compact)) {
    return CompanionVoiceIntent.understood;
  }
  if (_askExplainRe.hasMatch(text) || _askExplainRe.hasMatch(compact)) {
    return CompanionVoiceIntent.askExplain;
  }
  if (_repeatRe.hasMatch(text) || _repeatRe.hasMatch(compact)) {
    return CompanionVoiceIntent.repeat;
  }
  if (_continueRe.hasMatch(text) || _continueRe.hasMatch(compact)) {
    return CompanionVoiceIntent.continueLearn;
  }
  return CompanionVoiceIntent.unknown;
}

/// CoachMotion from live session flags + last recognized intent.
CoachMotion companionCoachMotion({
  required bool recording,
  required bool tutorSpeaking,
  required bool thinking,
  CompanionVoiceIntent? lastIntent,
}) {
  if (recording) return CoachMotion.listening;
  if (thinking) return CoachMotion.thinking;
  if (tutorSpeaking) return CoachMotion.speaking;
  if (lastIntent != null && lastIntent != CompanionVoiceIntent.unknown) {
    return lastIntent.expressionMotion;
  }
  return CoachMotion.idle;
}
