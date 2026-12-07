/// 单词闪卡：跨模块词袋 → 5–10 词抽卡 → 5W1H 故事 + 中译英判分。
///
/// 后端接口见 `services/api/app/routers/flashcards.py`。
class PoolWord {
  const PoolWord({
    required this.id,
    required this.lemma,
    this.pos = '',
    this.ipa = '',
    this.gloss = '',
    this.module = 'vocab',
    this.dayKey = '',
    this.createdAt = '',
  });

  final int id;
  final String lemma;
  final String pos;
  final String ipa;
  final String gloss;
  final String module;
  final String dayKey;
  final String createdAt;

  String get moduleLabel => switch (module) {
    'vocab' => '背单词',
    'video' => '视频',
    'reading' => '阅读',
    'grammar' => '语法',
    _ => '收藏',
  };

  factory PoolWord.fromJson(Map<String, dynamic> json) => PoolWord(
    id: (json['id'] as num?)?.toInt() ?? 0,
    lemma: '${json['lemma'] ?? ''}'.trim(),
    pos: '${json['pos'] ?? ''}'.trim(),
    ipa: '${json['ipa'] ?? ''}'.trim(),
    gloss: '${json['gloss'] ?? ''}'.trim(),
    module: '${json['module'] ?? 'vocab'}'.trim(),
    dayKey: '${json['day_key'] ?? ''}'.trim(),
    createdAt: '${json['created_at'] ?? ''}'.trim(),
  );
}

class FlashcardWord {
  const FlashcardWord({
    required this.lemma,
    this.pos = '',
    this.ipa = '',
    this.gloss = '',
  });

  final String lemma;
  final String pos;
  final String ipa;
  final String gloss;

  factory FlashcardWord.fromJson(Map<String, dynamic> json) => FlashcardWord(
    lemma: '${json['lemma'] ?? ''}'.trim(),
    pos: '${json['pos'] ?? ''}'.trim(),
    ipa: '${json['ipa'] ?? ''}'.trim(),
    gloss: '${json['gloss'] ?? ''}'.trim(),
  );
}

/// 5W1H 故事要素。
class StoryPlan {
  const StoryPlan({
    this.who = '',
    this.where = '',
    this.when = '',
    this.what = '',
    this.why = '',
    this.how = '',
  });

  final String who;
  final String where;
  final String when;
  final String what;
  final String why;
  final String how;

  bool get isEmpty =>
      who.isEmpty && where.isEmpty && when.isEmpty && what.isEmpty;

  List<(String, String)> get entries => <(String, String)>[
    ('时间 When', when),
    ('地点 Where', where),
    ('人物 Who', who),
    ('事件 What', what),
    ('动机 Why', why),
    ('方式 How', how),
  ].where(( (String, String) e) => e.$2.isNotEmpty).toList();

  factory StoryPlan.fromJson(Map<String, dynamic> json) => StoryPlan(
    who: '${json['who'] ?? ''}'.trim(),
    where: '${json['where'] ?? ''}'.trim(),
    when: '${json['when'] ?? ''}'.trim(),
    what: '${json['what'] ?? ''}'.trim(),
    why: '${json['why'] ?? ''}'.trim(),
    how: '${json['how'] ?? ''}'.trim(),
  );
}

/// 卡内目标词在故事里的位置（① ② ③ 标记）。
class StorySlot {
  const StorySlot({
    required this.n,
    required this.word,
    this.meaning = '',
    this.sentence = 1,
  });

  final int n;
  final String word;
  final String meaning;
  final int sentence;

  factory StorySlot.fromJson(Map<String, dynamic> json) => StorySlot(
    n: (json['n'] as num?)?.toInt() ?? 0,
    word: '${json['word'] ?? ''}'.trim(),
    meaning: '${json['meaning'] ?? ''}'.trim(),
    sentence: (json['sentence'] as num?)?.toInt() ?? 1,
  );
}

class FlashcardCard {
  const FlashcardCard({
    required this.id,
    required this.words,
    required this.storyZh,
    this.dayKey = '',
    this.slots = const <StorySlot>[],
    this.plan = const StoryPlan(),
    this.status = 'READY',
    this.imageUrl = '',
    this.createdAt = '',
    this.bestScore = 0,
    this.translated = false,
    this.rarity = 'N',
  });

  final String id;
  final List<FlashcardWord> words;
  final String storyZh;
  final String dayKey;
  final List<StorySlot> slots;
  final StoryPlan plan;
  final String status;
  final String imageUrl;
  final String createdAt;
  final int bestScore;

  /// 至少提交过一次中译英。列表用它标「待翻译」。
  final bool translated;

  /// N | R | SR | SSR | UR | GR
  final String rarity;

  DateTime? get createdAtDate =>
      DateTime.tryParse(createdAt)?.toLocal() ??
      DateTime.tryParse(dayKey)?.toLocal();

  factory FlashcardCard.fromJson(Map<String, dynamic> json) => FlashcardCard(
    id: '${json['id'] ?? ''}'.trim(),
    words: <FlashcardWord>[
      for (final Object? raw in (json['words'] as List<Object?>? ?? const <Object?>[]))
        if (raw is Map<String, dynamic>) FlashcardWord.fromJson(raw),
    ],
    storyZh: '${json['story_zh'] ?? ''}'.trim(),
    dayKey: '${json['day_key'] ?? ''}'.trim(),
    slots: <StorySlot>[
      for (final Object? raw in (json['slots'] as List<Object?>? ?? const <Object?>[]))
        if (raw is Map<String, dynamic>) StorySlot.fromJson(raw),
    ],
    plan: StoryPlan.fromJson(
      (json['plan'] as Map<String, dynamic>?) ?? const <String, dynamic>{},
    ),
    status: '${json['status'] ?? 'READY'}'.trim(),
    imageUrl: '${json['image_url'] ?? ''}'.trim(),
    createdAt: '${json['created_at'] ?? ''}'.trim(),
    bestScore: (json['best_score'] as num?)?.toInt() ?? 0,
    translated: json.containsKey('translated')
        ? json['translated'] == true
        : ((json['best_score'] as num?)?.toInt() ?? 0) > 0,
    rarity: (() {
      final String raw = '${json['rarity'] ?? 'N'}'.trim().toUpperCase();
      const Set<String> known = <String>{'N', 'R', 'SR', 'SSR', 'UR', 'GR'};
      return known.contains(raw) ? raw : 'N';
    })(),
  );
}

/// 稀有度展示文案与色板（深色优先）。
extension FlashcardRarityX on String {
  String get rarityLabel => switch (this) {
    'R' => 'R',
    'SR' => 'SR',
    'SSR' => 'SSR',
    'UR' => 'UR 闪卡',
    'GR' => 'GR',
    _ => 'N',
  };

  bool get isShiny => this == 'UR' || this == 'GR' || this == 'SSR';
}

class FlashcardQuota {
  const FlashcardQuota({
    this.plan = 'free',
    this.freeUsed = 0,
    this.freeLimit = 3,
    this.freeLeft = 3,
    this.monthUsed = 0,
    this.monthLimit = 30,
    this.monthLeft = 30,
    this.pricePerCard = 0.8,
    this.priceMonthly = 9,
    this.packLeft = 0,
  });

  final String plan;
  final int freeUsed;
  final int freeLimit;
  final int freeLeft;
  final int monthUsed;
  final int monthLimit;
  final int monthLeft;
  final double pricePerCard;
  final double priceMonthly;

  /// 加量包剩余张数（与包月/免费额度独立叠加）。
  final int packLeft;

  bool get isMonthly => plan == 'monthly';
  int get left => isMonthly ? monthLeft : freeLeft;
  int get total => isMonthly ? monthLimit : freeLimit;

  String get summary => isMonthly
      ? '包月额度 剩 $monthLeft / $monthLimit'
      : '免费体验 剩 $freeLeft / $freeLimit';

  factory FlashcardQuota.fromJson(Map<String, dynamic> json) => FlashcardQuota(
    plan: '${json['plan'] ?? 'free'}'.trim(),
    freeUsed: (json['free_used'] as num?)?.toInt() ?? 0,
    freeLimit: (json['free_limit'] as num?)?.toInt() ?? 3,
    freeLeft: (json['free_left'] as num?)?.toInt() ?? 0,
    monthUsed: (json['month_used'] as num?)?.toInt() ?? 0,
    monthLimit: (json['month_limit'] as num?)?.toInt() ?? 30,
    monthLeft: (json['month_left'] as num?)?.toInt() ?? 0,
    pricePerCard: (json['price_per_card'] as num?)?.toDouble() ?? 0.8,
    priceMonthly: (json['price_monthly'] as num?)?.toDouble() ?? 9,
    packLeft: (json['pack_left'] as num?)?.toInt() ?? 0,
  );
}

/// 中译英批改结果。
class FlashcardGrade {
  const FlashcardGrade({
    required this.score,
    this.used = const <String>[],
    this.missed = const <String>[],
    this.accuracy = '',
    this.idiom = '',
    this.encouragement = '',
  });

  final int score;
  final List<String> used;
  final List<String> missed;
  final String accuracy;
  final String idiom;
  final String encouragement;

  bool get full => missed.isEmpty;

  factory FlashcardGrade.fromJson(Map<String, dynamic> json) {
    final Map<String, dynamic> coverage =
        (json['coverage'] as Map<String, dynamic>?) ?? const <String, dynamic>{};
    final Map<String, dynamic> feedback =
        (json['feedback'] as Map<String, dynamic>?) ?? const <String, dynamic>{};
    List<String> list(Object? raw) => <String>[
      for (final Object? item in (raw as List<Object?>? ?? const <Object?>[]))
        if (item is String && item.trim().isNotEmpty) item.trim(),
    ];
    return FlashcardGrade(
      score: (json['score'] as num?)?.toInt() ?? 0,
      used: list(coverage['used']),
      missed: list(coverage['missed']),
      accuracy: '${feedback['accuracy'] ?? ''}'.trim(),
      idiom: '${feedback['idiom'] ?? ''}'.trim(),
      encouragement: '${feedback['encouragement'] ?? ''}'.trim(),
    );
  }
}
