/// How the digital human explains. The learner still produces English.
enum CoachExplainStyle {
  /// Chinese-primary explanations; English only for words, chunks, and lines.
  zhTeacher,

  /// Spoken English only. On-screen gloss may still show Chinese.
  enTeacher;

  static const String storageKey = 'coach_explain_style';

  String get storageValue => switch (this) {
        CoachExplainStyle.zhTeacher => 'zh_teacher',
        CoachExplainStyle.enTeacher => 'en_teacher',
      };

  String get replyLanguage =>
      this == CoachExplainStyle.zhTeacher ? 'zh' : 'en';

  bool get speaksChinese => this == CoachExplainStyle.zhTeacher;

  static CoachExplainStyle fromStorage(String? raw) {
    switch ((raw ?? '').trim()) {
      case 'en_teacher':
      case 'en':
        return CoachExplainStyle.enTeacher;
      case 'zh_teacher':
      case 'zh':
        return CoachExplainStyle.zhTeacher;
      default:
        return CoachExplainStyle.zhTeacher;
    }
  }

  /// PET / IELTS-style bands start on the foreign-teacher voice.
  static CoachExplainStyle defaultForBand(String band) {
    switch (band.trim().toUpperCase()) {
      case 'B2':
      case 'C1':
      case 'C2':
        return CoachExplainStyle.enTeacher;
      default:
        return CoachExplainStyle.zhTeacher;
    }
  }
}
