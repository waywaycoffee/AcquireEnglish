/// Live-class player model (design-confirmed dialogue classroom).
///
/// Board images are classroom blackboard stills inside the chat stream —
/// never deep-link back into the original film/novel player.
class LiveclassLesson {
  const LiveclassLesson({
    required this.id,
    required this.title,
    required this.sourceLabel,
    required this.boardKind,
    required this.scenes,
  });

  final String id;
  final String title;

  /// Quiet attribution, e.g. "Friends · S02E05" — not a seek control.
  final String sourceLabel;

  /// `film` | `novel`
  final String boardKind;
  final List<LiveclassScene> scenes;

  bool get isNovelBoard => boardKind == 'novel';

  /// Project ECS basic-lesson / papermorph JSON into the live-class player.
  ///
  /// Returns `null` when the payload has no usable scenes — callers must show
  /// an error instead of silently swapping in the borrow sample lesson.
  static LiveclassLesson? tryFromGeneratedPayload(
    Map<String, dynamic> payload, {
    String fallbackTitle = '今日私教课',
  }) {
    final Map<String, dynamic> papermorph = payload['papermorph'] is Map
        ? Map<String, dynamic>.from(payload['papermorph'] as Map)
        : const <String, dynamic>{};
    final Object? sceneRaw = papermorph['scenes'] ??
        payload['scene_list'] ??
        (payload['script'] is Map
            ? (payload['script'] as Map)['scene_list']
            : null) ??
        (payload['script'] is Map
            ? (payload['script'] as Map)['segments']
            : null);
    final List<dynamic> rows =
        sceneRaw is List ? List<dynamic>.from(sceneRaw) : const <dynamic>[];
    final List<String> words = (payload['words'] is List)
        ? (payload['words'] as List)
            .map((dynamic e) => '$e'.trim())
            .where((String w) => w.isNotEmpty)
            .take(6)
            .toList(growable: false)
        : const <String>[];
    final String id =
        '${payload['lesson_id'] ?? payload['script_id'] ?? papermorph['lesson_id'] ?? 'generated'}'
            .trim();
    final String title =
        '${payload['title'] ?? papermorph['title'] ?? fallbackTitle}'.trim();
    final String source = '${payload['source'] ?? ''}'.trim();
    final String materialType =
        '${payload['material_type'] ?? payload['source_type'] ?? ''}'
            .trim()
            .toLowerCase();
    final String boardHint =
        '${payload['board_kind'] ?? papermorph['board_kind'] ?? ''}'
            .trim()
            .toLowerCase();
    final String boardKind = _resolveBoardKind(
      boardHint: boardHint,
      materialType: materialType,
      title: title,
      source: source,
    );
    final List<LiveclassScene> scenes = <LiveclassScene>[];
    for (int i = 0; i < rows.length; i++) {
      final Object? row = rows[i];
      if (row is! Map) continue;
      final Map<String, dynamic> m = Map<String, dynamic>.from(row);
      final String rawKind =
          '${m['kind'] ?? m['type'] ?? 'explain'}'.trim().toLowerCase();
      final String kind = switch (rawKind) {
        'quiz_spoken' || 'shadow' => 'shadow',
        'quiz_choice' || 'quiz' => 'quiz',
        'summary' => 'summary',
        _ => 'explain',
      };
      final String sceneTitle =
          '${m['title'] ?? '环节 ${i + 1}'}'.trim();
      final String narration =
          '${m['narration'] ?? m['text'] ?? sceneTitle}'.trim();
      final String demo =
          '${m['demo_text'] ?? m['example'] ?? ''}'.trim();
      final Object? q = m['question'];
      final Map<String, dynamic>? question =
          q is Map ? Map<String, dynamic>.from(q) : null;
      final String quizPrompt =
          '${question?['prompt'] ?? (kind == 'quiz' ? demo : '')}'.trim();
      final List<LiveclassWordCard> cards = <LiveclassWordCard>[];
      final Object? board = m['board'];
      if (board is List) {
        for (final Object? item in board.take(4)) {
          final String label = '$item'.trim();
          if (label.isEmpty) continue;
          cards.add(LiveclassWordCard(word: label, gloss: ''));
        }
      }
      if (cards.isEmpty && demo.isNotEmpty) {
        for (final String token in demo
            .split(RegExp(r'\s+'))
            .where((String t) => RegExp(r'[A-Za-z]').hasMatch(t))
            .take(4)) {
          cards.add(LiveclassWordCard(word: token, gloss: ''));
        }
      }
      scenes.add(
        LiveclassScene(
          kind: kind,
          title: sceneTitle.isEmpty ? '环节 ${i + 1}' : sceneTitle,
          narration: narration.isEmpty ? sceneTitle : narration,
          demoText: demo,
          boardCaption: demo.isNotEmpty ? demo : sceneTitle,
          wordCards: cards,
          quizPrompt: quizPrompt,
          quizOptions: kind == 'quiz'
              ? _syntheticQuizOptions(
                  focus: demo.isNotEmpty
                      ? demo
                      : (words.isNotEmpty ? words.first : 'practice'),
                )
              : const <LiveclassQuizOption>[],
        ),
      );
    }
    if (scenes.isEmpty) {
      return null;
    }
    if (scenes.last.kind != 'summary' && words.isNotEmpty) {
      scenes.add(
        LiveclassScene(
          kind: 'summary',
          title: '今天学会了',
          narration: '带走这些表达，下节课继续练。',
          boardCaption: '本课完成',
          wordCards: words
              .map((String w) => LiveclassWordCard(word: w, gloss: ''))
              .toList(growable: false),
        ),
      );
    }
    return LiveclassLesson(
      id: id.isEmpty ? 'generated_lesson' : id,
      title: title.isEmpty ? fallbackTitle : title,
      sourceLabel: source.isEmpty ? 'AI 私教生成' : 'AI 私教 · $source',
      boardKind: boardKind,
      scenes: List<LiveclassScene>.unmodifiable(scenes),
    );
  }

  /// Prefer [tryFromGeneratedPayload]; this throws when scenes are empty.
  factory LiveclassLesson.fromGeneratedPayload(
    Map<String, dynamic> payload, {
    String fallbackTitle = '今日私教课',
  }) {
    final LiveclassLesson? live = tryFromGeneratedPayload(
      payload,
      fallbackTitle: fallbackTitle,
    );
    if (live == null) {
      throw StateError('empty_liveclass_scenes');
    }
    return live;
  }
}

String _resolveBoardKind({
  required String boardHint,
  required String materialType,
  required String title,
  required String source,
}) {
  if (boardHint == 'film' || boardHint == 'novel') return boardHint;
  if (materialType.contains('novel') ||
      materialType.contains('reading') ||
      materialType.contains('book')) {
    return 'novel';
  }
  if (materialType.contains('film') ||
      materialType.contains('video') ||
      materialType.contains('episode') ||
      materialType.contains('movie')) {
    return 'film';
  }
  final String blob = '$title $source'.toLowerCase();
  if (blob.contains('小说') ||
      blob.contains('阅读') ||
      blob.contains('novel') ||
      blob.contains('prince') ||
      blob.contains('小王子')) {
    return 'novel';
  }
  if (blob.contains('影视') ||
      blob.contains('friends') ||
      blob.contains('film') ||
      blob.contains('剧')) {
    return 'film';
  }
  // Private oral default leans film-still board (sample borrow lesson).
  return 'film';
}

List<LiveclassQuizOption> _syntheticQuizOptions({required String focus}) {
  final String clean = focus
      .replaceAll(RegExp(r'[^\w\s\-]'), ' ')
      .split(RegExp(r'\s+'))
      .where((String t) => t.length >= 3)
      .take(1)
      .join();
  final String answer = clean.isEmpty ? 'practice' : clean;
  return <LiveclassQuizOption>[
    LiveclassQuizOption(letter: 'A', word: answer, gloss: '本课焦点', correct: true),
    const LiveclassQuizOption(
      letter: 'B',
      word: 'borrow',
      gloss: '借入',
      correct: false,
    ),
    const LiveclassQuizOption(
      letter: 'C',
      word: 'return',
      gloss: '归还',
      correct: false,
    ),
    const LiveclassQuizOption(
      letter: 'D',
      word: 'recommend',
      gloss: '推荐',
      correct: false,
    ),
  ];
}

class LiveclassScene {
  const LiveclassScene({
    required this.kind,
    required this.title,
    required this.narration,
    this.demoText = '',
    this.boardCaption = '',
    this.wordCards = const <LiveclassWordCard>[],
    this.quizPrompt = '',
    this.quizOptions = const <LiveclassQuizOption>[],
  });

  /// explain | shadow | quiz | summary
  final String kind;
  final String title;
  final String narration;
  final String demoText;
  final String boardCaption;
  final List<LiveclassWordCard> wordCards;
  final String quizPrompt;
  final List<LiveclassQuizOption> quizOptions;
}

class LiveclassWordCard {
  const LiveclassWordCard({
    required this.word,
    required this.gloss,
    this.glyph = '',
  });

  final String word;
  final String gloss;
  final String glyph;
}

class LiveclassQuizOption {
  const LiveclassQuizOption({
    required this.letter,
    required this.word,
    required this.gloss,
    required this.correct,
  });

  final String letter;
  final String word;
  final String gloss;
  final bool correct;
}

/// Borrow / return sample — film-still board in dialogue stream.
LiveclassLesson get sampleFilmBorrowLesson => const LiveclassLesson(
      id: 'sample_film_borrow_v1',
      title: '基础课 · 借还书',
      sourceLabel: 'Friends · S02E05',
      boardKind: 'film',
      scenes: <LiveclassScene>[
        LiveclassScene(
          kind: 'explain',
          title: '认识 borrow 和 return',
          narration:
              '这一幕里，Monica 想从 Joey 那儿借这本书。我们先学这句：Can I borrow this?',
          demoText: 'Can I borrow this?',
          boardCaption: 'Can I borrow this?',
          wordCards: <LiveclassWordCard>[
            LiveclassWordCard(word: 'borrow', gloss: '借入（从片中情景）', glyph: '借'),
            LiveclassWordCard(word: 'return', gloss: '归还（下一幕同片源）', glyph: '还'),
          ],
        ),
        LiveclassScene(
          kind: 'shadow',
          title: '跟读 borrow 的用法',
          narration: '很好。borrow 是「借入」。你来跟读这句，右下出镜即可。',
          demoText: 'Can I borrow this?',
          boardCaption: 'Can I borrow this?',
          wordCards: <LiveclassWordCard>[
            LiveclassWordCard(word: 'Can', gloss: '', glyph: ''),
            LiveclassWordCard(word: 'I', gloss: '', glyph: ''),
            LiveclassWordCard(word: 'borrow', gloss: '重点', glyph: '借'),
            LiveclassWordCard(word: 'this', gloss: '', glyph: ''),
          ],
        ),
        LiveclassScene(
          kind: 'explain',
          title: '认识 recommend',
          narration: '同一课堂继续：recommend 表示推荐给别人。',
          demoText: 'I recommend this book.',
          boardCaption: 'I recommend this book.',
          wordCards: <LiveclassWordCard>[
            LiveclassWordCard(
              word: 'recommend',
              gloss: '推荐；安利',
              glyph: '荐',
            ),
          ],
        ),
        LiveclassScene(
          kind: 'quiz',
          title: '选对用法',
          narration: '看板书截图：角色伸手拿书。选对填空词。',
          demoText: 'Can I ____ this book?',
          boardCaption: '____ this book?',
          quizPrompt: 'Can I ____ this book?',
          quizOptions: <LiveclassQuizOption>[
            LiveclassQuizOption(
              letter: 'A',
              word: 'borrow',
              gloss: '借入',
              correct: true,
            ),
            LiveclassQuizOption(
              letter: 'B',
              word: 'return',
              gloss: '归还',
              correct: false,
            ),
            LiveclassQuizOption(
              letter: 'C',
              word: 'recommend',
              gloss: '推荐',
              correct: false,
            ),
            LiveclassQuizOption(
              letter: 'D',
              word: 'lend',
              gloss: '借出',
              correct: false,
            ),
          ],
        ),
        LiveclassScene(
          kind: 'summary',
          title: '今天学会了',
          narration: '带走三张词卡。额度示意：样例课不扣费。',
          boardCaption: '本课完成',
          wordCards: <LiveclassWordCard>[
            LiveclassWordCard(word: 'borrow', gloss: '借入', glyph: '借'),
            LiveclassWordCard(word: 'return', gloss: '归还', glyph: '还'),
            LiveclassWordCard(word: 'recommend', gloss: '推荐', glyph: '荐'),
          ],
        ),
      ],
    );

/// Little Prince sample — novel illustration board in dialogue stream.
LiveclassLesson get sampleNovelPrinceLesson => const LiveclassLesson(
      id: 'sample_novel_prince_v1',
      title: '阅读伴学 · 小王子',
      sourceLabel: '《小王子》· 狐狸与麦田',
      boardKind: 'novel',
      scenes: <LiveclassScene>[
        LiveclassScene(
          kind: 'explain',
          title: '认识 tame',
          narration:
              '狐狸教小王子：真正重要的东西，眼睛看不见。我们先抓住 tame（驯服 / 建立羁绊）。',
          demoText:
              'You become responsible, forever, for what you have tamed.',
          boardCaption: '狐狸与麦田',
          wordCards: <LiveclassWordCard>[
            LiveclassWordCard(word: 'tame', gloss: '驯服；建立羁绊', glyph: '驯'),
            LiveclassWordCard(
              word: 'responsible',
              gloss: '负责任的',
              glyph: '责',
            ),
          ],
        ),
        LiveclassScene(
          kind: 'shadow',
          title: '跟读关键句',
          narration: '跟读这句。可以说中文，老师会帮你落到英文。',
          demoText:
              'You become responsible, forever, for what you have tamed.',
          boardCaption: '狐狸与麦田',
          wordCards: <LiveclassWordCard>[
            LiveclassWordCard(word: 'tame', gloss: '重点', glyph: '驯'),
          ],
        ),
        LiveclassScene(
          kind: 'quiz',
          title: '选对含义',
          narration: 'tame 在这段里更接近哪个意思？',
          demoText: 'tame',
          boardCaption: '狐狸与麦田',
          quizPrompt: 'tame 在本段的核心意思是？',
          quizOptions: <LiveclassQuizOption>[
            LiveclassQuizOption(
              letter: 'A',
              word: '建立羁绊',
              gloss: 'become responsible',
              correct: true,
            ),
            LiveclassQuizOption(
              letter: 'B',
              word: '单纯驯服动物',
              gloss: 'circus only',
              correct: false,
            ),
            LiveclassQuizOption(
              letter: 'C',
              word: '匆忙离开',
              gloss: 'leave fast',
              correct: false,
            ),
            LiveclassQuizOption(
              letter: 'D',
              word: '忘记约定',
              gloss: 'forget',
              correct: false,
            ),
          ],
        ),
        LiveclassScene(
          kind: 'summary',
          title: '今天学会了',
          narration: '带走 tame / responsible。插图只作板书，不跳回原书页。',
          boardCaption: '本课完成',
          wordCards: <LiveclassWordCard>[
            LiveclassWordCard(word: 'tame', gloss: '驯服；羁绊', glyph: '驯'),
            LiveclassWordCard(
              word: 'responsible',
              gloss: '负责任的',
              glyph: '责',
            ),
          ],
        ),
      ],
    );
