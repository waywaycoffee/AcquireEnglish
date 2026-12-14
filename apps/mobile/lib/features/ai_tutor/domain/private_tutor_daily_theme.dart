import '../../learner_model/domain/learner_skill_profile.dart';

/// Rotating oral themes for AI 私教「今日课」— never hardcode the borrow sample.
class PrivateTutorDailyTheme {
  const PrivateTutorDailyTheme({
    required this.slug,
    required this.labelZh,
    required this.words,
    required this.promptHint,
  });

  final String slug;
  final String labelZh;
  final List<String> words;
  final String promptHint;

  /// Stable day key (local calendar) used as material_id suffix / cache key.
  static String dayKey([DateTime? now]) {
    final DateTime d = now ?? DateTime.now();
    final String m = d.month.toString().padLeft(2, '0');
    final String day = d.day.toString().padLeft(2, '0');
    return '${d.year}$m$day';
  }

  /// Pick a theme by day-of-year so consecutive days rotate.
  static PrivateTutorDailyTheme forDay([DateTime? now]) {
    final DateTime d = now ?? DateTime.now();
    final int index = d.difference(DateTime(d.year)).inDays % themes.length;
    return themes[index];
  }

  static const List<PrivateTutorDailyTheme> themes = <PrivateTutorDailyTheme>[
    PrivateTutorDailyTheme(
      slug: 'cafe_order',
      labelZh: '咖啡店点单',
      words: <String>['order', 'latte', 'receipt'],
      promptHint: '咖啡店点单：点饮料、确认规格、拿小票。',
    ),
    PrivateTutorDailyTheme(
      slug: 'reschedule',
      labelZh: '预约改期',
      words: <String>['appointment', 'reschedule', 'available'],
      promptHint: '打电话改约：说明原因、提出新时间、确认。',
    ),
    PrivateTutorDailyTheme(
      slug: 'directions',
      labelZh: '问路指路',
      words: <String>['direction', 'corner', 'across'],
      promptHint: '街头问路：问路、听懂指路、确认地标。',
    ),
    PrivateTutorDailyTheme(
      slug: 'small_talk',
      labelZh: '寒暄开场',
      words: <String>['weekend', 'recently', 'catch'],
      promptHint: '熟人寒暄：周末过得怎样、近况、约下次。',
    ),
    PrivateTutorDailyTheme(
      slug: 'hotel_checkin',
      labelZh: '酒店入住',
      words: <String>['reservation', 'check-in', 'luggage'],
      promptHint: '酒店前台：报预订名、入住、行李与房卡。',
    ),
    PrivateTutorDailyTheme(
      slug: 'feedback',
      labelZh: '礼貌反馈',
      words: <String>['feedback', 'prefer', 'appreciate'],
      promptHint: '礼貌提意见：说明问题、提出偏好、致谢。',
    ),
    PrivateTutorDailyTheme(
      slug: 'shopping',
      labelZh: '商场试衣',
      words: <String>['fitting', 'size', 'exchange'],
      promptHint: '服装店：试穿、换尺码、退换规则。',
    ),
  ];
}

/// Use recent unresolved errors. Never interpolate arbitrary material text.
PrivateTutorDailyTheme personalLesson(
  Iterable<ProbeAttempt> history,
  DateTime now,
) {
  final base = PrivateTutorDailyTheme.forDay(now);
  final cutoff = DateTime(now.year, now.month, now.day - 13);
  final latest = <String, ProbeAttempt>{};
  for (final p in history) {
    if (p.day.isBefore(cutoff) || p.day.isAfter(now)) continue;
    final key = p.skill.name + ':' + p.itemId;
    if (latest[key] == null || latest[key]!.day.isBefore(p.day))
      latest[key] = p;
  }
  final missed = latest.values.where((p) => !p.correct).toList()
    ..sort((a, b) => b.day.compareTo(a.day));
  final words = missed
      .where(
        (p) =>
            p.skill == LearnerSkill.vocab &&
            RegExp(r"^[a-zA-Z][a-zA-Z'-]{0,29}$").hasMatch(p.itemId),
      )
      .map((p) => p.itemId)
      .take(3)
      .toList();
  final counts = <LearnerSkill, int>{};
  for (final p in missed) {
    counts.update(p.skill, (n) => n + 1, ifAbsent: () => 1);
  }
  if (counts.isEmpty) return base;
  final focus = counts.keys.reduce((a, b) => counts[a]! >= counts[b]! ? a : b);
  final (label, hint) = switch (focus) {
    LearnerSkill.vocab => (
      '易忘词复习',
      'Ask for recall before giving a clue, then reuse the words in a new dialogue.',
    ),
    LearnerSkill.listening => (
      '听辨训练',
      'Read a short sentence twice and ask the learner to repeat the missing words.',
    ),
    LearnerSkill.reading => (
      '阅读理解',
      'Give a short passage and ask for a retelling with supporting details.',
    ),
    LearnerSkill.speaking => (
      '跟读纠音',
      'Model short phrases, pause for shadowing, then ask for a second attempt.',
    ),
  };
  final targets = words.isEmpty ? base.words : words;
  return PrivateTutorDailyTheme(
    slug: [base.slug, focus.name, ...targets].join('_'),
    labelZh: label,
    words: targets,
    promptHint: base.promptHint + '. ' + hint,
  );
}
