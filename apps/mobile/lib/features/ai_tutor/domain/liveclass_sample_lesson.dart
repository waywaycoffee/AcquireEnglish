/// One-off sample lesson for the live-class player (design-confirmed layout).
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
