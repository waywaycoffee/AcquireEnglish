/// Product modes under **伴读** (material-bound companion FSM).
///
/// Not to be confused with **私教** (`/private-tutor`): AI-generated oral
/// classroom lessons. Keep `/ai-tutor` route IDs stable.
enum CompanionMode {
  /// 随时问伴读 — Q&A on the video / novel the user is studying.
  askAnytime,

  /// 围着素材精讲跟读 — still material FSM (teach → practice → feedback),
  /// not a standalone 私教口语课.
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
        CompanionMode.askAnytime => '随时问伴读',
        CompanionMode.dailyLesson => '素材精讲',
      };

  String get railTitle => '伴读';

  String get greetingHint => switch (this) {
        CompanionMode.askAnytime =>
          '随时问：词义、语法、怎么说都行。围绕你正在看的视频 / 读的小说 / 绘本交流与出题。',
        CompanionMode.dailyLesson =>
          '按状态机围着当前素材推进：讲解 → 练习 → 反馈。整节口语私教课请去「私教」。',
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
    // guided / daily / empty → material guided FSM (not 私教 classroom)
    return CompanionMode.dailyLesson;
  }
}
