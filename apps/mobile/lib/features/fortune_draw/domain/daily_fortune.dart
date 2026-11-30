import 'dart:math';

/// Daily fortune after finishing the planned review (once per calendar day).
enum FortuneTier {
  good,
  medium,
  bad,
}

class DailyFortune {
  const DailyFortune({
    required this.tier,
    required this.title,
    required this.summary,
    required this.advice,
    required this.dayKey,
  });

  final FortuneTier tier;
  final String title;
  final String summary;
  final String advice;
  final String dayKey;

  /// 70% good · 15% medium · 15% bad
  static FortuneTier rollTier([Random? rng]) {
    final int n = (rng ?? Random()).nextInt(100);
    if (n < 70) return FortuneTier.good;
    if (n < 85) return FortuneTier.medium;
    return FortuneTier.bad;
  }

  static String dayKeyOf([DateTime? now]) {
    final DateTime d = now ?? DateTime.now();
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }

  static DailyFortune generate({
    required String dayKey,
    Random? rng,
  }) {
    final Random r = rng ?? Random();
    final FortuneTier tier = rollTier(r);
    final List<_FortuneCopy> pool = switch (tier) {
      FortuneTier.good => _goodCopy,
      FortuneTier.medium => _mediumCopy,
      FortuneTier.bad => _badCopy,
    };
    final _FortuneCopy pick = pool[r.nextInt(pool.length)];
    return DailyFortune(
      tier: tier,
      title: pick.title,
      summary: pick.summary,
      advice: pick.advice,
      dayKey: dayKey,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'tier': tier.name,
        'title': title,
        'summary': summary,
        'advice': advice,
        'dayKey': dayKey,
      };

  factory DailyFortune.fromJson(Map<String, dynamic> json) {
    final String tierName = '${json['tier'] ?? 'good'}';
    final FortuneTier tier = FortuneTier.values.firstWhere(
      (FortuneTier t) => t.name == tierName,
      orElse: () => FortuneTier.good,
    );
    return DailyFortune(
      tier: tier,
      title: '${json['title'] ?? '今日运势'}',
      summary: '${json['summary'] ?? ''}',
      advice: '${json['advice'] ?? ''}',
      dayKey: '${json['dayKey'] ?? ''}',
    );
  }
}

class _FortuneCopy {
  const _FortuneCopy(this.title, this.summary, this.advice);
  final String title;
  final String summary;
  final String advice;
}

const List<_FortuneCopy> _goodCopy = <_FortuneCopy>[
  _FortuneCopy(
    '大吉 · 记忆顺风',
    '今天记单词特别灵光，复习节奏会很顺。',
    '适合一口气清掉到期卡，再挑 3 个难词多听两遍。',
  ),
  _FortuneCopy(
    '上上签 · 听力开挂',
    '耳朵今天很灵敏，听音辨义容易一次到位。',
    '做听写或影子跟读 5 分钟，效果会翻倍。',
  ),
  _FortuneCopy(
    '好运 · 坚持有回报',
    '你的连续学习正在显灵，状态稳、心态轻。',
    '把今天的薄弱词读出声，好运还能“锁”住。',
  ),
  _FortuneCopy(
    '吉 · 开口好运',
    '开口说英语的勇气指数偏高。',
    '找一句今天学过的句子，大声说两遍送给自己。',
  ),
];

const List<_FortuneCopy> _mediumCopy = <_FortuneCopy>[
  _FortuneCopy(
    '中吉 · 稳中有进',
    '整体平稳，进步在细节里，不急不躁刚刚好。',
    '先复习到期卡，再挑一个小目标（比如 5 个新词）。',
  ),
  _FortuneCopy(
    '平签 · 慢慢来也行',
    '今天不算爆发日，但适合把基础打牢。',
    '把昨天忘的词再过一遍，比追新更划算。',
  ),
  _FortuneCopy(
    '中平 · 宜专注',
    '分心指数略高，专注 15 分钟就能扳回来。',
    '关掉通知，只做一轮复习，完成就收工。',
  ),
];

const List<_FortuneCopy> _badCopy = <_FortuneCopy>[
  _FortuneCopy(
    '小凶 · 宜慢不宜急',
    '状态有点飘，硬背容易烦；放慢反而记得住。',
    '今天只求“完成复习”，别加码新词，睡前再听一遍即可。',
  ),
  _FortuneCopy(
    '下签 · 小心分心',
    '干扰偏多，一次做太久容易走神。',
    '拆成两小段复习，中间站起来走动 1 分钟。',
  ),
  _FortuneCopy(
    '波折签 · 多温柔一点',
    '记得慢一点没关系，坏运气也挡不住你打卡。',
    '答错的词标出来，明天优先看它们——坏签变好签。',
  ),
];
