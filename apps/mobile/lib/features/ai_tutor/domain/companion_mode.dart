/// Product modes under 伴学 (formerly 导师).
///
/// Keep `/ai-tutor` route IDs stable; these are display + prompt flags.
enum CompanionMode {
  /// 随时问伴学 — content-module sidekick (Doubao-like).
  /// Casual Q&A from video/reading/words; light correction; not a formal lesson.
  askAnytime,

  /// 每天一节课 — formal daily class teacher.
  /// Structured lesson: greeting → goal → teach → practice → feedback → correct → retry.
  dailyLesson,
}

extension CompanionModeX on CompanionMode {
  /// Wire value for API `companion_mode` and analytics.
  String get apiValue => switch (this) {
        CompanionMode.askAnytime => 'ask_anytime',
        CompanionMode.dailyLesson => 'daily_lesson',
      };

  /// Existing session query `mode=` (`ask` | `guided`).
  String get sessionQueryMode => switch (this) {
        CompanionMode.askAnytime => 'ask',
        CompanionMode.dailyLesson => 'guided',
      };

  String get shortLabel => switch (this) {
        CompanionMode.askAnytime => '随时问伴学',
        CompanionMode.dailyLesson => '每天一节课',
      };

  String get railTitle => '伴学 · 数字人';

  String get greetingHint => switch (this) {
        CompanionMode.askAnytime =>
          '随时问：词义、语法、怎么说都行。我会简短答、轻纠错，不打断你学内容。',
        CompanionMode.dailyLesson =>
          '今天按课堂节奏来：先定目标 → 讲解示范 → 你开口练 → 我反馈纠错 → 再试一次。',
      };

  bool get isAskAnytime => this == CompanionMode.askAnytime;

  bool get isDailyLesson => this == CompanionMode.dailyLesson;

  /// Parse from route `mode=` / `companion=` / legacy guided|ask.
  static CompanionMode parse({
    String? mode,
    String? companion,
  }) {
    final String c = (companion ?? '').trim().toLowerCase();
    if (c == 'ask_anytime' || c == 'anytime' || c == 'companion') {
      return CompanionMode.askAnytime;
    }
    if (c == 'daily_lesson' || c == 'daily' || c == 'lesson' || c == 'teacher') {
      return CompanionMode.dailyLesson;
    }
    final String m = (mode ?? '').trim().toLowerCase();
    if (m == 'ask' || m == 'qa' || m == 'anytime') {
      return CompanionMode.askAnytime;
    }
    // guided / daily / empty → formal lesson (home default)
    return CompanionMode.dailyLesson;
  }
}
