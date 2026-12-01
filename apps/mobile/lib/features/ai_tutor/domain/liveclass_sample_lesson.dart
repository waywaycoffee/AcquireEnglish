/// Live-class player model (design-confirmed layout).
///
/// Board images are treated as classroom blackboard stills — never deep-link
/// back into the original film/novel player.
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

  /// Project ECS basic-lesson / papermorph JSON into the live-class player.
  factory LiveclassLesson.fromGeneratedPayload(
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
            .split(RegExp(r"\s+"))
            .where((String t) => RegExp(r"[A-Za-z]").hasMatch(t))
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
      return sampleFilmBorrowLesson;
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
      boardKind: 'novel',
      scenes: List<LiveclassScene>.unmodifiable(scenes),
    );
  }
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

/// Borrow / return sample — film-still board, 5 beats.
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
              '截图只作课堂板书。我们用片中情景学 borrow（借入）和 return（归还）。',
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
          narration: '看大屏口型，右下出镜跟读。截图当板书，不跳原片。',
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
          narration: '看左帧：角色伸手拿书。选对填空词。',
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
