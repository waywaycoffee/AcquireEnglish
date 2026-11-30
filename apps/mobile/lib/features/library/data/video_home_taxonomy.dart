import '../presentation/library_mock_data.dart';

/// Fixed number of pure-English Bilibili collections per video column.
const int kVideoColumnCollectionSlots = 5;

enum VideoColumnKind {
  /// Always-on rails (每日精选 etc.).
  curated,

  /// Maps 1:1 to onboarding [interestIds].
  interest,

  /// Skill / format rails (TED、口语、听力…).
  skill,

  /// Grade-band rails (小学…职场成人).
  grade,
}

/// One homepage / shelf column. Collections (5 BVs) are filled in a later pass.
class VideoHomeCategory {
  const VideoHomeCategory({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.kind,
    required this.match,
    this.interestId,
    this.gradeId,
    this.collectionSlots = kVideoColumnCollectionSlots,
  });

  final String id;
  final String title;
  final String subtitle;
  final VideoColumnKind kind;

  /// Onboarding interest id when [kind] == interest.
  final String? interestId;

  /// Onboarding ageBand id when [kind] == grade.
  final String? gradeId;

  /// Reserved slots for curated pure-English 合集 (default 5).
  final int collectionSlots;

  final bool Function(LibraryCourseData course) match;
}

bool _hay(LibraryCourseData c, List<String> keys) {
  final String h =
      '${c.title} ${c.description} ${c.category} ${c.sourceLabel}'.toLowerCase();
  return keys.any(h.contains);
}

/// Full video-home column catalog — interests + skills + grades.
/// Collection BVids are attached later; columns are visible now.
final List<VideoHomeCategory> kVideoHomeCategories = <VideoHomeCategory>[
  // —— 精选 ——
  VideoHomeCategory(
    id: 'daily_pick',
    title: '每日精选',
    subtitle: '全英原声 · 按水平轮换',
    kind: VideoColumnKind.curated,
    match: (_) => true,
  ),
  VideoHomeCategory(
    id: 'for_you',
    title: '为你推荐',
    subtitle: '按年级 + 兴趣固定专栏',
    kind: VideoColumnKind.curated,
    match: (_) => true,
  ),

  // —— 兴趣专栏（对齐 onboarding interestIds）——
  VideoHomeCategory(
    id: 'interest_travel',
    title: '旅行',
    subtitle: '出行、城市、景点全英解说',
    kind: VideoColumnKind.interest,
    interestId: 'travel',
    match: (LibraryCourseData c) =>
        _hay(c, const <String>['travel', 'city', 'hotel', '旅行', '旅游', 'airport']),
  ),
  VideoHomeCategory(
    id: 'interest_drama',
    title: '影视',
    subtitle: '剧集片段 · 电影原声精听',
    kind: VideoColumnKind.interest,
    interestId: 'drama',
    match: (LibraryCourseData c) => _hay(
      c,
      const <String>['film', 'movie', 'drama', 'series', '影视', '电影', '美剧', '英剧'],
    ),
  ),
  VideoHomeCategory(
    id: 'interest_games',
    title: '游戏',
    subtitle: '游戏实况 / 解说（英语口播）',
    kind: VideoColumnKind.interest,
    interestId: 'games',
    match: (LibraryCourseData c) =>
        _hay(c, const <String>['game', 'gaming', 'esports', '游戏', '电竞']),
  ),
  VideoHomeCategory(
    id: 'interest_campus',
    title: '校园',
    subtitle: '学校生活 · 留学校园英语',
    kind: VideoColumnKind.interest,
    interestId: 'campus',
    match: (LibraryCourseData c) => _hay(
      c,
      const <String>['campus', 'school', 'university', 'college', '校园', '学校', '留学'],
    ),
  ),
  VideoHomeCategory(
    id: 'interest_business',
    title: '职场',
    subtitle: '商务沟通 · 职场场景',
    kind: VideoColumnKind.interest,
    interestId: 'business',
    match: (LibraryCourseData c) => _hay(
      c,
      const <String>['business', 'workplace', 'office', '职场', '商务', 'meeting'],
    ),
  ),
  VideoHomeCategory(
    id: 'interest_tech',
    title: '科技',
    subtitle: '科技科普 · 产品发布全英',
    kind: VideoColumnKind.interest,
    interestId: 'tech',
    match: (LibraryCourseData c) => _hay(
      c,
      const <String>['tech', 'robot', 'computer', 'ai', '科技', '编程', 'science'],
    ),
  ),
  VideoHomeCategory(
    id: 'interest_daily',
    title: '日常生活',
    subtitle: '生活口语 · 日常情景',
    kind: VideoColumnKind.interest,
    interestId: 'daily',
    match: (LibraryCourseData c) => _hay(
      c,
      const <String>['daily', 'morning', 'vlog', '日常', '生活', 'routine'],
    ),
  ),

  // —— 技能 / 体裁 ——
  VideoHomeCategory(
    id: 'ted',
    title: 'TED / 演讲',
    subtitle: '演讲精听 · 观点表达',
    kind: VideoColumnKind.skill,
    match: (LibraryCourseData c) =>
        _hay(c, const <String>['ted', 'talk', 'speech', '演讲']),
  ),
  VideoHomeCategory(
    id: 'oral',
    title: '口语实战',
    subtitle: '对话 · 跟读 · 场景口语',
    kind: VideoColumnKind.skill,
    match: (LibraryCourseData c) => _hay(
      c,
      const <String>[
        'oral',
        'dialogue',
        'conversation',
        'speaking',
        '口语',
        '对话',
        '跟读',
      ],
    ),
  ),
  VideoHomeCategory(
    id: 'listening',
    title: '听力精听',
    subtitle: '慢速 / 新闻 / 精听训练',
    kind: VideoColumnKind.skill,
    match: (LibraryCourseData c) => _hay(
      c,
      const <String>['listening', 'voa', 'bbc', 'news', '听力', '精听', '慢速'],
    ),
  ),
  VideoHomeCategory(
    id: 'pronunciation',
    title: '发音音标',
    subtitle: 'IPA · 口型 · 连读弱读',
    kind: VideoColumnKind.skill,
    match: (LibraryCourseData c) => _hay(
      c,
      const <String>[
        'pronunciation',
        'ipa',
        'phonics',
        '音标',
        '发音',
        '连读',
        '弱读',
      ],
    ),
  ),
  VideoHomeCategory(
    id: 'exam',
    title: '考试备考',
    subtitle: '四六级 / 雅思 / 托福听力向',
    kind: VideoColumnKind.skill,
    match: (LibraryCourseData c) => _hay(
      c,
      const <String>['ielts', 'toefl', 'cet', '雅思', '托福', '四六级', '考研', '考试'],
    ),
  ),
  VideoHomeCategory(
    id: 'bilingual',
    title: '双语精选',
    subtitle: '英文字幕优先 · 可看中文注释',
    kind: VideoColumnKind.skill,
    match: (LibraryCourseData c) =>
        _hay(c, const <String>['双语', 'bilingual']) ||
        c.episodes.any(
          (LibraryEpisodeItem e) =>
              e.hasEnglishSubtitles && e.hasChineseSubtitles,
        ),
  ),

  // —— 年级专栏 ——
  VideoHomeCategory(
    id: 'grade_primary',
    title: '小学',
    subtitle: '启蒙 · 简单词汇 · 动画向',
    kind: VideoColumnKind.grade,
    gradeId: 'primary',
    match: (LibraryCourseData c) => _hay(
      c,
      const <String>['kids', 'children', 'primary', '小学', '少儿', '启蒙', '动画'],
    ),
  ),
  VideoHomeCategory(
    id: 'grade_junior',
    title: '初中',
    subtitle: '校园话题 · 基础精听',
    kind: VideoColumnKind.grade,
    gradeId: 'junior',
    match: (LibraryCourseData c) =>
        _hay(c, const <String>['junior', 'middle school', '初中']),
  ),
  VideoHomeCategory(
    id: 'grade_senior',
    title: '高中',
    subtitle: '话题拓展 · 考试衔接',
    kind: VideoColumnKind.grade,
    gradeId: 'senior',
    match: (LibraryCourseData c) =>
        _hay(c, const <String>['senior', 'high school', '高中']),
  ),
  VideoHomeCategory(
    id: 'grade_college',
    title: '大学',
    subtitle: '学术科普 · 留学场景',
    kind: VideoColumnKind.grade,
    gradeId: 'college',
    match: (LibraryCourseData c) => _hay(
      c,
      const <String>['college', 'university', 'academic', '大学', '留学'],
    ),
  ),
  VideoHomeCategory(
    id: 'grade_adult',
    title: '职场成人',
    subtitle: '商务与生活进阶',
    kind: VideoColumnKind.grade,
    gradeId: 'adult',
    match: (LibraryCourseData c) =>
        _hay(c, const <String>['adult', 'workplace', '职场', '成人']),
  ),
];

List<VideoHomeCategory> videoCategoriesOfKind(VideoColumnKind kind) =>
    kVideoHomeCategories
        .where((VideoHomeCategory c) => c.kind == kind)
        .toList(growable: false);

VideoHomeCategory? videoCategoryById(String id) {
  for (final VideoHomeCategory c in kVideoHomeCategories) {
    if (c.id == id) return c;
  }
  return null;
}
