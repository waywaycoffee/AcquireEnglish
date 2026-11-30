/// Formal「每天一节课」steps for selected source material (not 随时问伴学).
enum TutorLessonStep {
  intro,
  demo,
  shadow,
  substitute,
  dialogue,
  summary,
}

extension TutorLessonStepX on TutorLessonStep {
  int get index1 => index + 1;

  String get title => switch (this) {
    TutorLessonStep.intro => '开场定目标',
    TutorLessonStep.demo => '讲解示范',
    TutorLessonStep.shadow => '跟读练习',
    TutorLessonStep.substitute => '替换再练',
    TutorLessonStep.dialogue => '场景对话',
    TutorLessonStep.summary => '反馈小结',
  };

  String get detail => switch (this) {
    TutorLessonStep.intro => '寒暄并确认今天要学会的表达',
    TutorLessonStep.demo => '老师语音讲解示范来源中的真实句子',
    TutorLessonStep.shadow => '放慢语速分句开口；听反馈后纠错再试',
    TutorLessonStep.substitute => '换词说出自己的句子，老师给脚手架提示',
    TutorLessonStep.dialogue => '和老师完成 2～3 轮交流并即时纠错',
    TutorLessonStep.summary => '查看表现、复习要点，可切到随时问伴学深挖',
  };

  static const List<TutorLessonStep> all = TutorLessonStep.values;
}

List<String> tutorSourceLines(String raw, {int maxLines = 8}) {
  return raw
      .split(RegExp(r'[\n。.!?]'))
      .map((String s) => s.trim())
      .where((String s) => s.length >= 3)
      .take(maxLines.clamp(1, 12))
      .toList(growable: false);
}

/// Rough speaking score 0–100 from token overlap (guided shadow / substitute).
int tutorUtteranceScore(String target, String attempt) {
  final Set<String> want = RegExp(r"[A-Za-z']+")
      .allMatches(target.toLowerCase())
      .map((Match m) => m.group(0)!)
      .where((String w) => w.length > 1)
      .toSet();
  if (want.isEmpty) return attempt.trim().isEmpty ? 0 : 70;
  final Set<String> got = RegExp(r"[A-Za-z']+")
      .allMatches(attempt.toLowerCase())
      .map((Match m) => m.group(0)!)
      .where((String w) => w.length > 1)
      .toSet();
  if (got.isEmpty) return 0;
  final int hit = want.where(got.contains).length;
  return ((hit / want.length) * 100).round().clamp(0, 100);
}

List<String> tutorKeyExpressions(List<String> lines) {
  final List<String> out = <String>[];
  for (final String line in lines) {
    for (final Match m in RegExp(r"[A-Za-z][A-Za-z'-]{3,}").allMatches(line)) {
      final String w = m.group(0)!.toLowerCase();
      if (const <String>{
        'this',
        'that',
        'with',
        'from',
        'have',
        'been',
        'were',
        'what',
        'when',
        'your',
        'they',
        'them',
        'there',
        'about',
        'hello',
        'welcome',
        'name',
        'english',
        'first',
        'episode',
        'learning',
      }.contains(w)) {
        continue;
      }
      if (!out.contains(w)) out.add(w);
      if (out.length >= 8) return out;
    }
  }
  return out;
}
