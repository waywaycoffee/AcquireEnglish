import '../../onboarding/domain/onboarding_profile.dart';
import '../presentation/library_mock_data.dart';

/// Fixed number of pure-English Bilibili collections per video column.
const int kVideoColumnCollectionSlots = 5;

/// Minimum score for a keyword hit to count as a column match.
const int kVideoCategoryMinScore = 8;

enum VideoColumnKind {
  curated,
  interest,
  skill,
  grade,
}

/// One homepage / shelf column. Collections (5 BVs) are filled in a later pass.
class VideoHomeCategory {
  const VideoHomeCategory({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.kind,
    this.keywords = const <String>[],
    this.strongKeywords = const <String>[],
    this.interestId,
    this.gradeId,
    this.collectionSlots = kVideoColumnCollectionSlots,
    this.extraCourseMatch,
  });

  final String id;
  final String title;
  final String subtitle;
  final VideoColumnKind kind;
  /// Soft keywords (title/desc). Short English tokens use word-boundary match.
  final List<String> keywords;
  /// High-weight markers (usually Chinese labels or exact column phrases).
  final List<String> strongKeywords;
  final String? interestId;
  final String? gradeId;
  final int collectionSlots;
  final bool Function(LibraryCourseData course)? extraCourseMatch;

  bool matchesCourse(LibraryCourseData course) {
    if (keywords.isEmpty && strongKeywords.isEmpty) {
      return extraCourseMatch?.call(course) ?? true;
    }
    return scoreCourse(course) >= kVideoCategoryMinScore ||
        (extraCourseMatch?.call(course) ?? false);
  }

  bool Function(LibraryCourseData course) get match => matchesCourse;

  bool matchesHaystack(String haystack) {
    if (keywords.isEmpty && strongKeywords.isEmpty) return true;
    return scoreHaystack(haystack) >= kVideoCategoryMinScore;
  }

  bool matchesFeed({
    required String title,
    String? description,
    List<String> tags = const <String>[],
    String author = '',
  }) {
    return scoreFeed(
          title: title,
          description: description,
          tags: tags,
          author: author,
        ) >=
        kVideoCategoryMinScore;
  }

  int scoreCourse(LibraryCourseData course) {
    final int base = scoreHaystack(
      '${course.title} ${course.description} ${course.category} ${course.sourceLabel}',
    );
    final String spoken = course.spokenLanguage.trim().toLowerCase();
    // Pure Chinese narration is rarely a good fit for English-learning rails.
    if (spoken.startsWith('zh') && kind != VideoColumnKind.curated) {
      return (base * 0.35).round();
    }
    return base;
  }

  int scoreFeed({
    required String title,
    String? description,
    List<String> tags = const <String>[],
    String author = '',
  }) {
    // Title/description must score first; feed `matched_tag` alone never wins.
    final int body = scoreHaystack('$title ${description ?? ''} $author');
    if (body <= 0) return 0;
    final int tagScore = scoreHaystack(tags.join(' '));
    return body * 3 + tagScore;
  }

  int scoreHaystack(String raw) {
    final String h = raw.toLowerCase();
    if (h.trim().isEmpty) return 0;
    int score = 0;
    for (final String key in strongKeywords) {
      final String k = key.toLowerCase().trim();
      if (k.isEmpty) continue;
      if (_containsKeyword(h, k)) {
        score += 18 + k.length.clamp(0, 12);
      }
    }
    for (final String key in keywords) {
      final String k = key.toLowerCase().trim();
      if (k.isEmpty) continue;
      if (_containsKeyword(h, k)) {
        score += 6 + (k.length >= 5 ? 4 : 0);
      }
    }
    return score;
  }
}

bool _containsKeyword(String haystack, String key) {
  // Short Latin tokens need word boundaries (`ai` must not hit `said`/`daily`).
  final bool shortLatin = RegExp(r'^[a-z0-9]{1,3}$').hasMatch(key);
  if (shortLatin) {
    return RegExp('\\b${RegExp.escape(key)}\\b').hasMatch(haystack);
  }
  // Multi-word English: require contiguous phrase.
  if (key.contains(' ') && RegExp(r'^[a-z0-9 \\-]+$').hasMatch(key)) {
    return haystack.contains(key);
  }
  return haystack.contains(key);
}

final List<VideoHomeCategory> kVideoHomeCategories = <VideoHomeCategory>[
  VideoHomeCategory(
    id: 'daily_pick',
    title: '每日精选',
    subtitle: '全英原声 · 按水平轮换',
    kind: VideoColumnKind.curated,
  ),
  VideoHomeCategory(
    id: 'bob',
    title: 'Bob Canadian',
    subtitle: '加拿大生活口语 · 已书面授权',
    kind: VideoColumnKind.curated,
    strongKeywords: const <String>[
      'bob the canadian',
      'learn english with bob',
      'bob canadian',
    ],
    keywords: const <String>['bob'],
  ),
  VideoHomeCategory(
    id: 'volka',
    title: 'Volka',
    subtitle: '慢速口语启蒙 · 已书面授权',
    kind: VideoColumnKind.curated,
    strongKeywords: const <String>['volka english', 'volka'],
    keywords: const <String>['volka', 'slow english podcast'],
  ),
  VideoHomeCategory(
    id: 'for_you',
    title: '为你推荐',
    subtitle: '按年级 + 兴趣固定专栏',
    kind: VideoColumnKind.curated,
  ),
  VideoHomeCategory(
    id: 'interest_travel',
    title: '旅行',
    subtitle: '出行、城市、景点全英解说',
    kind: VideoColumnKind.interest,
    interestId: 'travel',
    strongKeywords: const <String>['旅行', '旅游', '出行 vlog', 'travel vlog'],
    keywords: const <String>[
      'travel',
      'airport',
      'hotel',
      'sightseeing',
      'tourism',
      'vacation',
      'backpack',
    ],
  ),
  VideoHomeCategory(
    id: 'interest_drama',
    title: '影视',
    subtitle: '剧集片段 · 电影原声精听',
    kind: VideoColumnKind.interest,
    interestId: 'drama',
    strongKeywords: const <String>['影视', '电影', '美剧', '英剧', '剧集'],
    keywords: const <String>[
      'movie clip',
      'film clip',
      'tv series',
      'sitcom',
      'drama series',
      'english movie',
    ],
  ),
  VideoHomeCategory(
    id: 'interest_games',
    title: '游戏',
    subtitle: '游戏实况 / 解说（英语口播）',
    kind: VideoColumnKind.interest,
    interestId: 'games',
    strongKeywords: const <String>[
      '游戏',
      '电竞',
      '实况',
      '我的世界',
      'minecraft',
      '麦块',
    ],
    keywords: const <String>[
      'gameplay',
      'gaming',
      'esports',
      'speedrun',
      'walkthrough',
      'let\'s play',
      'minecraft',
      'mine craft',
    ],
  ),
  VideoHomeCategory(
    id: 'interest_campus',
    title: '校园',
    subtitle: '学校生活 · 留学校园英语',
    kind: VideoColumnKind.interest,
    interestId: 'campus',
    strongKeywords: const <String>['校园', '学校生活', '留学日常'],
    keywords: const <String>[
      'campus life',
      'dorm',
      'high school life',
      'university life',
      'student life',
    ],
  ),
  VideoHomeCategory(
    id: 'interest_business',
    title: '职场',
    subtitle: '商务沟通 · 职场场景',
    kind: VideoColumnKind.interest,
    interestId: 'business',
    strongKeywords: const <String>['职场', '商务英语', '办公英语'],
    keywords: const <String>[
      'workplace',
      'business english',
      'office english',
      'meeting english',
      'interview english',
    ],
  ),
  VideoHomeCategory(
    id: 'interest_tech',
    title: '科技',
    subtitle: '科技科普 · 产品发布全英',
    kind: VideoColumnKind.interest,
    interestId: 'tech',
    strongKeywords: const <String>['科技', '数码', '编程'],
    keywords: const <String>[
      'tech review',
      'robotics',
      'computer science',
      'artificial intelligence',
      'software',
      'gadget',
      'science news',
    ],
  ),
  VideoHomeCategory(
    id: 'interest_daily',
    title: '日常生活',
    subtitle: '生活口语 · 日常情景',
    kind: VideoColumnKind.interest,
    interestId: 'daily',
    strongKeywords: const <String>['日常生活', '日常口语', '生活英语'],
    keywords: const <String>[
      'daily english',
      'daily routine',
      'morning routine',
      'vlog english',
      'everyday english',
    ],
  ),
  VideoHomeCategory(
    id: 'ted',
    title: 'TED / 演讲',
    subtitle: '演讲精听 · 观点表达',
    kind: VideoColumnKind.skill,
    strongKeywords: const <String>['ted', 'ted-ed', 'ted talk', '演讲'],
    keywords: const <String>['keynote', 'public speaking', 'inspirational talk'],
  ),
  VideoHomeCategory(
    id: 'oral',
    title: '口语实战',
    subtitle: '对话 · 跟读 · 场景口语',
    kind: VideoColumnKind.skill,
    strongKeywords: const <String>['口语', '跟读', '情景对话'],
    keywords: const <String>[
      'oral english',
      'dialogue practice',
      'conversation practice',
      'shadowing',
      'speak english',
    ],
  ),
  VideoHomeCategory(
    id: 'listening',
    title: '听力精听',
    subtitle: '慢速 / 新闻 / 精听训练',
    kind: VideoColumnKind.skill,
    strongKeywords: const <String>['听力', '精听', '慢速英语'],
    keywords: const <String>[
      'listening practice',
      'voa',
      'bbc learning',
      'slow english',
      'news english',
    ],
  ),
  VideoHomeCategory(
    id: 'pronunciation',
    title: '发音音标',
    subtitle: 'IPA · 口型 · 连读弱读',
    kind: VideoColumnKind.skill,
    strongKeywords: const <String>['音标', '发音', '口型'],
    keywords: const <String>[
      'pronunciation',
      'ipa',
      'phonics',
      'connected speech',
      'weak forms',
    ],
  ),
  VideoHomeCategory(
    id: 'exam',
    title: '考试备考',
    subtitle: '四六级 / 雅思 / 托福听力向',
    kind: VideoColumnKind.skill,
    strongKeywords: const <String>['雅思', '托福', '四六级', '考研英语', '考试'],
    keywords: const <String>[
      'ielts',
      'toefl',
      'cet-4',
      'cet-6',
      'cet4',
      'cet6',
      'gre verbal',
    ],
  ),
  VideoHomeCategory(
    id: 'bilingual',
    title: '双语精选',
    subtitle: '英文字幕优先 · 可看中文注释',
    kind: VideoColumnKind.skill,
    strongKeywords: const <String>['双语', '中英字幕', 'bilingual'],
    keywords: const <String>['dual subtitle', 'en zh subtitle'],
    extraCourseMatch: (LibraryCourseData c) => c.episodes.any(
      (LibraryEpisodeItem e) => e.hasEnglishSubtitles && e.hasChineseSubtitles,
    ),
  ),
  VideoHomeCategory(
    id: 'grade_primary',
    title: '小学',
    subtitle: '启蒙 · 简单词汇 · 动画向',
    kind: VideoColumnKind.grade,
    gradeId: 'primary',
    strongKeywords: const <String>['小学', '少儿', '启蒙'],
    keywords: const <String>['kids english', 'children english', 'cartoon english'],
  ),
  VideoHomeCategory(
    id: 'grade_junior',
    title: '初中',
    subtitle: '校园话题 · 基础精听',
    kind: VideoColumnKind.grade,
    gradeId: 'junior',
    strongKeywords: const <String>['初中'],
    keywords: const <String>['junior high', 'middle school english'],
  ),
  VideoHomeCategory(
    id: 'grade_senior',
    title: '高中',
    subtitle: '话题拓展 · 考试衔接',
    kind: VideoColumnKind.grade,
    gradeId: 'senior',
    strongKeywords: const <String>['高中'],
    keywords: const <String>['senior high', 'high school english'],
  ),
  VideoHomeCategory(
    id: 'grade_college',
    title: '大学',
    subtitle: '学术科普 · 留学场景',
    kind: VideoColumnKind.grade,
    gradeId: 'college',
    strongKeywords: const <String>['大学', '留学'],
    keywords: const <String>['college english', 'university english', 'academic english'],
  ),
  VideoHomeCategory(
    id: 'grade_adult',
    title: '职场成人',
    subtitle: '商务与生活进阶',
    kind: VideoColumnKind.grade,
    gradeId: 'adult',
    strongKeywords: const <String>['成人英语', '职场成人'],
    keywords: const <String>['adult english', 'professional english'],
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

/// Best exclusive interest/skill column for a feed item (or null if weak).
VideoHomeCategory? bestInterestOrSkillCategoryForFeed({
  required String title,
  String? description,
  List<String> tags = const <String>[],
  String author = '',
}) {
  VideoHomeCategory? best;
  int bestScore = 0;
  for (final VideoHomeCategory c in kVideoHomeCategories) {
    if (c.kind != VideoColumnKind.interest && c.kind != VideoColumnKind.skill) {
      continue;
    }
    final int score = c.scoreFeed(
      title: title,
      description: description,
      tags: tags,
      author: author,
    );
    if (score > bestScore) {
      bestScore = score;
      best = c;
    }
  }
  if (bestScore < kVideoCategoryMinScore) return null;
  return best;
}

VideoHomeCategory? bestInterestOrSkillCategoryForCourse(LibraryCourseData course) {
  VideoHomeCategory? best;
  int bestScore = 0;
  for (final VideoHomeCategory c in kVideoHomeCategories) {
    if (c.kind != VideoColumnKind.interest && c.kind != VideoColumnKind.skill) {
      continue;
    }
    final int score = c.scoreCourse(course);
    final bool extra = c.extraCourseMatch?.call(course) ?? false;
    final int adjusted = extra ? score + 20 : score;
    if (adjusted > bestScore) {
      bestScore = adjusted;
      best = c;
    }
  }
  if (bestScore < kVideoCategoryMinScore) return null;
  return best;
}

/// Pencil video-home rails: core curated + user interest columns.
///
/// Order: 每日精选 → Bob → Volka → TED/演讲 → 口语实战 → interests.
/// When [interestIds] is empty, appends every interest column so the home
/// still has browseable rows before preferences are set.
List<VideoHomeCategory> videoHomeFeaturedRails({
  List<String> interestIds = const <String>[],
}) {
  final List<VideoHomeCategory> out = <VideoHomeCategory>[];
  for (final String id in const <String>[
    'daily_pick',
    'bob',
    'volka',
    'ted',
    'oral',
  ]) {
    final VideoHomeCategory? cat = videoCategoryById(id);
    if (cat != null) out.add(cat);
  }
  final List<VideoHomeCategory> interests =
      videoCategoriesOfKind(VideoColumnKind.interest);
  if (interestIds.isEmpty) {
    out.addAll(interests);
  } else {
    final Set<String> seen = <String>{};
    for (final String id in interestIds) {
      final String key = id.trim();
      if (key.isEmpty || !seen.add(key)) continue;
      for (final VideoHomeCategory c in interests) {
        if (c.interestId == key) {
          out.add(c);
          break;
        }
      }
    }
  }
  return out;
}

/// Full personalized rail list (shelf / 「更多」 pages). Video home uses
/// [videoHomeFeaturedRails] instead.
List<VideoHomeCategory> videoHomeRailsFor({
  List<String> interestIds = const <String>[],
  String? ageBandId,
}) {
  final List<VideoHomeCategory> out = <VideoHomeCategory>[];
  final VideoHomeCategory? daily = videoCategoryById('daily_pick');
  if (daily != null) out.add(daily);
  final List<VideoHomeCategory> interests =
      videoCategoriesOfKind(VideoColumnKind.interest);
  if (interestIds.isEmpty) {
    out.addAll(interests);
  } else {
    final Set<String> wanted = interestIds.toSet();
    out.addAll(
      interests.where(
        (VideoHomeCategory c) =>
            c.interestId != null && wanted.contains(c.interestId),
      ),
    );
  }
  out.addAll(videoCategoriesOfKind(VideoColumnKind.skill));
  final String matrixAge = matrixAgeIdForLearnerStage(ageBandId);
  out.addAll(
    videoCategoriesOfKind(VideoColumnKind.grade).where(
      (VideoHomeCategory c) => c.gradeId == matrixAge,
    ),
  );
  return out;
}
