import 'coach_animation_timeline.dart';

/// 八种教学表情，对应 `assets/img/digital_human/<char>/face_<expr>_mouth<0-2>.webp`。
///
/// 与 Python 侧 `ai_tutor_demo/face_state.py` 的 EXPRESSIONS 保持同名，
/// 便于两端共用一套资产与 manifest。
enum FaceExpression { neutral, praise, correct, think, expect, demo, aha, empathy }

extension FaceExpressionX on FaceExpression {
  String get slug => name;

  /// 情绪强烈的表情只开到 1 档：大张口配皱眉会读成"吼人"。
  int get maxMouthLevel =>
      (this == FaceExpression.correct || this == FaceExpression.empathy) ? 1 : 2;
}

/// 现有 FSM 意图 → 表情。listening 用 expect（"等你开口"），
/// encouraging 用 empathy（失败安抚），celebrating 用 praise。
FaceExpression faceExpressionFor(CoachMotion motion) {
  switch (motion) {
    case CoachMotion.idle:
      return FaceExpression.neutral;
    case CoachMotion.listening:
      return FaceExpression.expect;
    case CoachMotion.thinking:
      return FaceExpression.think;
    case CoachMotion.speaking:
      // Default teaching talk. Prefer [speakingFaceHint] / expressionOverride
      // for question / praise / aha lines so the face is not stuck on demo.
      return FaceExpression.demo;
    case CoachMotion.encouraging:
      return FaceExpression.empathy;
    case CoachMotion.celebrating:
      return FaceExpression.praise;
  }
}

/// Deterministic expression cue from the TTS line (no LLM).
///
/// Returns null to keep [faceExpressionFor] (usually `demo` while speaking).
FaceExpression? speakingFaceHint(String text) {
  final String t = text.trim();
  if (t.isEmpty) return null;
  if (RegExp(
    r'(太棒|做得好|非常好|恭喜|Great job|Well done|Excellent|Congratulations|Nice work)',
    caseSensitive: false,
  ).hasMatch(t)) {
    return FaceExpression.praise;
  }
  if (RegExp(
    r'(再试|没关系|差一点|Almost|Try again|One more|Keep going)',
    caseSensitive: false,
  ).hasMatch(t)) {
    return FaceExpression.empathy;
  }
  if (RegExp(
    r'(所以|规律|记住|关键是|窍门|Remember|The rule|So when)',
    caseSensitive: false,
  ).hasMatch(t)) {
    return FaceExpression.aha;
  }
  if (RegExp(r'[?？]\s*$').hasMatch(t) ||
      RegExp(r'(吗|呢)\s*[。.!！]?\s*$').hasMatch(t) ||
      RegExp(r'^(what|why|how|when|where|who|which|can you|do you)\b',
              caseSensitive: false)
          .hasMatch(t)) {
    return FaceExpression.expect;
  }
  return null;
}

/// 口型五态压到三档。
///
/// `open` 直接上 2 档：当前 mouth1 资产张口幅度很小，若把常规音节压在 1 档，
/// 观感会像"几乎没张嘴"。`rounded` 留在 1 档做收束/轻开，保留三档节奏。
int faceMouthLevel(CoachViseme viseme) {
  switch (viseme) {
    case CoachViseme.closed:
      return 0;
    case CoachViseme.rounded:
      return 1;
    case CoachViseme.open:
    case CoachViseme.wide:
    case CoachViseme.teeth:
      return 2;
  }
}

/// 资产路径。档位按当前表情的 `maxMouthLevel` 封顶。
String faceGridAssetPath({
  required String char,
  required FaceExpression expression,
  required int mouthLevel,
  String root = 'assets/img/digital_human',
}) {
  final int capped = mouthLevel.clamp(0, expression.maxMouthLevel);
  return '$root/$char/face_${expression.slug}_mouth$capped.webp';
}

/// 静息眨眼 GIF；说话时应忽略，改用静帧切档。
String faceIdleAssetPath({
  required String char,
  required FaceExpression expression,
  String root = 'assets/img/digital_human',
}) =>
    '$root/$char/idle_${expression.slug}.gif';

/// 闭眼帧：与同表情的睁眼帧同一张脸、同一个底色，只差眼睑。
///
/// 16 个角色都有 8 张 `blink_<expr>.webp`；是否存在以 manifest 的
/// `expressions[expr].blink` 为准，缺帧时回落睁眼帧。
String faceBlinkAssetPath({
  required String char,
  required FaceExpression expression,
  String root = 'assets/img/digital_human',
}) =>
    '$root/$char/blink_${expression.slug}.webp';
