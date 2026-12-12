/// Live-class / K12 replay player model.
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
    this.vocab = const <LiveclassVocabItem>[],
    this.notes = const <LiveclassNoteItem>[],
    this.focusSentenceEn = '',
    this.focusBoard = const <String>[],
    this.unitLabel = '',
    this.goal = '',
    this.durationSec = 0,
    this.teacherLabel = '外教 · Emma',
  });

  final String id;
  final String title;

  /// Quiet attribution, e.g. "Friends · S02E05" — not a seek control.
  final String sourceLabel;

  /// `film` | `novel`
  final String boardKind;
  final List<LiveclassScene> scenes;

  /// K12「词汇卡片」tab — from ECS `replay.vocab` / `words`.
  final List<LiveclassVocabItem> vocab;

  /// K12「课堂笔记」tab — from ECS `replay.notes` or derived scenes.
  final List<LiveclassNoteItem> notes;

  /// Primary courseware sentence (clickable words).
  final String focusSentenceEn;
  final List<String> focusBoard;
  final String unitLabel;
  final String goal;
  final int durationSec;
  final String teacherLabel;

  bool get isNovelBoard => boardKind == 'novel';

  String get durationLabel {
    if (durationSec <= 0) {
      final int hint = scenes.isEmpty
          ? 180
          : (180 > 45 * scenes.length ? 180 : 45 * scenes.length);
      return '${(hint / 60).ceil()} 分钟';
    }
    return '${(durationSec / 60).ceil()} 分钟';
  }

  String coursewareSentenceFor(int sceneIndex) {
    if (focusSentenceEn.trim().isNotEmpty && sceneIndex <= 0) {
      return focusSentenceEn.trim();
    }
    if (scenes.isEmpty) return focusSentenceEn.trim();
    final int i = sceneIndex.clamp(0, scenes.length - 1);
    final String demo = scenes[i].demoText.trim();
    if (demo.isNotEmpty) return demo;
    return focusSentenceEn.trim();
  }

  List<String> tokenizeSentence(String sentence) {
    final List<String> out = <String>[];
    final RegExp re = RegExp(r"[A-Za-z]+(?:'[A-Za-z]+)?|[^\sA-Za-z]+");
    for (final RegExpMatch m in re.allMatches(sentence.trim())) {
      final String t = m.group(0)!.trim();
      if (t.isNotEmpty) out.add(t);
    }
    return out;
  }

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
    final Map<String, dynamic> script = payload['script'] is Map
        ? Map<String, dynamic>.from(payload['script'] as Map)
        : const <String, dynamic>{};
    final Map<String, dynamic> replay = payload['replay'] is Map
        ? Map<String, dynamic>.from(payload['replay'] as Map)
        : (script['replay'] is Map
              ? Map<String, dynamic>.from(script['replay'] as Map)
              : const <String, dynamic>{});
    final Object? sceneRaw =
        papermorph['scenes'] ??
        payload['scene_list'] ??
        script['scene_list'] ??
        script['segments'];
    final List<dynamic> rows = sceneRaw is List
        ? List<dynamic>.from(sceneRaw)
        : const <dynamic>[];
    final List<String> words = (payload['words'] is List)
        ? (payload['words'] as List)
              .map((dynamic e) => '$e'.trim())
              .where((String w) => w.isNotEmpty)
              .take(12)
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
    final List<String> segmentAudio = _segmentAudioUrls(script);
    final List<LiveclassScene> scenes = <LiveclassScene>[];
    for (int i = 0; i < rows.length; i++) {
      final Object? row = rows[i];
      if (row is! Map) continue;
      final Map<String, dynamic> m = Map<String, dynamic>.from(row);
      final String rawKind = '${m['kind'] ?? m['type'] ?? 'explain'}'
          .trim()
          .toLowerCase();
      final String kind = switch (rawKind) {
        'quiz_spoken' || 'shadow' => 'shadow',
        'quiz_choice' || 'quiz' => 'quiz',
        'summary' => 'summary',
        _ => 'explain',
      };
      final String sceneTitle = '${m['title'] ?? '环节 ${i + 1}'}'.trim();
      final String narration = '${m['narration'] ?? m['text'] ?? sceneTitle}'
          .trim();
      final String demo = '${m['demo_text'] ?? m['example'] ?? ''}'.trim();
      final String audioFromRow =
          '${m['demo_audio_url'] ?? m['audio_url'] ?? ''}'.trim();
      final String audio = audioFromRow.isNotEmpty
          ? audioFromRow
          : (i < segmentAudio.length ? segmentAudio[i] : '');
      final Object? q = m['question'];
      final Map<String, dynamic>? question = q is Map
          ? Map<String, dynamic>.from(q)
          : null;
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
        for (final String token
            in demo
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
          demoAudioUrl: audio,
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

    final List<LiveclassVocabItem> vocab = _parseVocab(
      replay['vocab'] ?? payload['vocab'] ?? script['vocab'],
      fallbackWords: words,
      scenes: scenes,
    );
    final int durationSec = _parseDurationSec(
      replay['duration_hint_sec'] ??
          script['duration_hint_sec'] ??
          payload['duration_hint_sec'],
      sceneCount: scenes.length,
    );
    final List<LiveclassNoteItem> notes = _parseNotes(
      replay['notes'] ?? payload['notes'] ?? script['notes'],
      scenes: scenes,
      durationSec: durationSec,
    );
    final String focusSentence = '${replay['focus_sentence_en'] ?? ''}'.trim();
    final List<String> focusBoard = (replay['focus_board'] is List)
        ? (replay['focus_board'] as List)
              .map((dynamic e) => '$e'.trim())
              .where((String s) => s.isNotEmpty)
              .take(4)
              .toList(growable: false)
        : const <String>[];
    final String unitLabel = '${replay['unit_label'] ?? title}'.trim();
    final String goal =
        '${payload['goal'] ?? replay['goal'] ?? script['goal'] ?? ''}'.trim();

    return LiveclassLesson(
      id: id.isEmpty ? 'generated_lesson' : id,
      title: title.isEmpty ? fallbackTitle : title,
      sourceLabel: source.isEmpty ? 'AI 私教生成' : 'AI 私教 · $source',
      boardKind: boardKind,
      scenes: List<LiveclassScene>.unmodifiable(scenes),
      vocab: List<LiveclassVocabItem>.unmodifiable(vocab),
      notes: List<LiveclassNoteItem>.unmodifiable(notes),
      focusSentenceEn: focusSentence.isNotEmpty
          ? focusSentence
          : scenes
                .map((LiveclassScene s) => s.demoText.trim())
                .firstWhere((String s) => s.isNotEmpty, orElse: () => ''),
      focusBoard: focusBoard.isNotEmpty
          ? focusBoard
          : vocab.take(3).map((LiveclassVocabItem v) => v.word).toList(),
      unitLabel: unitLabel.isEmpty ? title : unitLabel,
      goal: goal,
      durationSec: durationSec,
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

/// Prefetched teacher lines live on DH `script.segments`, not always on
/// papermorph scenes — pull them by index so the player can play OSS audio.
List<String> _segmentAudioUrls(Map<String, dynamic> script) {
  final Object? raw = script['segments'] ?? script['scene_list'];
  if (raw is! List) return const <String>[];
  return <String>[
    for (final Object? row in raw)
      if (row is Map)
        '${row['demo_audio_url'] ?? row['audio_url'] ?? ''}'.trim()
      else
        '',
  ];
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

int _parseDurationSec(Object? raw, {required int sceneCount}) {
  if (raw is int && raw > 0) return raw;
  if (raw is num && raw > 0) return raw.round();
  final int parsed = int.tryParse('$raw') ?? 0;
  if (parsed > 0) return parsed;
  final int n = sceneCount < 1 ? 1 : sceneCount;
  final int hint = 45 * n;
  return hint < 180 ? 180 : hint;
}

List<LiveclassVocabItem> _parseVocab(
  Object? raw, {
  required List<String> fallbackWords,
  required List<LiveclassScene> scenes,
}) {
  final List<LiveclassVocabItem> out = <LiveclassVocabItem>[];
  final Set<String> seen = <String>{};
  void add(String word, {String gloss = '', String phonetic = ''}) {
    final String w = word
        .replaceAll(RegExp(r"[^A-Za-z'-]+"), '')
        .trim()
        .toLowerCase();
    if (w.length < 2 || seen.contains(w)) return;
    seen.add(w);
    out.add(LiveclassVocabItem(word: w, gloss: gloss, phonetic: phonetic));
  }

  if (raw is List) {
    for (final Object? item in raw.take(12)) {
      if (item is Map) {
        add(
          '${item['word'] ?? item['lemma'] ?? ''}',
          gloss: '${item['gloss'] ?? item['meaning'] ?? item['cn'] ?? ''}',
          phonetic: '${item['phonetic'] ?? item['ipa'] ?? ''}',
        );
      } else {
        add('$item');
      }
    }
  }
  for (final String w in fallbackWords) {
    add(w);
  }
  for (final LiveclassScene s in scenes) {
    for (final LiveclassWordCard c in s.wordCards) {
      add(c.word, gloss: c.gloss);
    }
  }
  return out;
}

List<LiveclassNoteItem> _parseNotes(
  Object? raw, {
  required List<LiveclassScene> scenes,
  required int durationSec,
}) {
  final List<LiveclassNoteItem> out = <LiveclassNoteItem>[];
  if (raw is List) {
    for (int i = 0; i < raw.length && i < 8; i++) {
      final Object? item = raw[i];
      String text = '';
      String stamp = '';
      if (item is Map) {
        text = '${item['text'] ?? item['note'] ?? item['content'] ?? ''}'
            .trim();
        stamp = '${item['timestamp'] ?? item['time'] ?? ''}'.trim();
      } else {
        text = '$item'.trim();
      }
      if (text.isEmpty) continue;
      if (stamp.isEmpty && durationSec > 0) {
        final int t = ((i + 1) * durationSec / (raw.length + 1)).round();
        stamp =
            '${(t ~/ 60).toString().padLeft(2, '0')}:${(t % 60).toString().padLeft(2, '0')}';
      }
      out.add(LiveclassNoteItem(timestamp: stamp, text: text));
    }
  }
  if (out.isNotEmpty) return out;
  for (int i = 0; i < scenes.length && i < 6; i++) {
    final LiveclassScene s = scenes[i];
    final String prefix = switch (s.kind) {
      'shadow' => '跟读',
      'quiz' => '练习',
      'summary' => '小结',
      _ => '讲解',
    };
    final String body = s.title.isNotEmpty
        ? s.title
        : (s.demoText.isNotEmpty ? s.demoText : s.narration);
    if (body.trim().isEmpty) continue;
    final int t = 90 + i * 150;
    out.add(
      LiveclassNoteItem(
        timestamp:
            '${(t ~/ 60).toString().padLeft(2, '0')}:${(t % 60).toString().padLeft(2, '0')}',
        text: '$prefix：$body',
      ),
    );
  }
  return out;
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
    LiveclassQuizOption(
      letter: 'A',
      word: answer,
      gloss: '本课焦点',
      correct: true,
    ),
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
    this.demoAudioUrl = '',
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

  /// Prefetched teacher narration (OSS / media). Empty → device TTS.
  final String demoAudioUrl;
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

class LiveclassVocabItem {
  const LiveclassVocabItem({
    required this.word,
    this.gloss = '',
    this.phonetic = '',
  });

  final String word;
  final String gloss;
  final String phonetic;
}

class LiveclassNoteItem {
  const LiveclassNoteItem({required this.text, this.timestamp = ''});

  final String text;
  final String timestamp;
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
  focusSentenceEn: 'Can I borrow this?',
  focusBoard: <String>['borrow', 'return', 'recommend'],
  unitLabel: '基础课 · 借还书',
  durationSec: 12 * 60,
  vocab: <LiveclassVocabItem>[
    LiveclassVocabItem(word: 'borrow', gloss: '借入'),
    LiveclassVocabItem(word: 'return', gloss: '归还'),
    LiveclassVocabItem(word: 'recommend', gloss: '推荐'),
  ],
  notes: <LiveclassNoteItem>[
    LiveclassNoteItem(timestamp: '02:10', text: '句型：Can I borrow this?'),
    LiveclassNoteItem(timestamp: '05:40', text: 'borrow = 借入；return = 归还'),
    LiveclassNoteItem(timestamp: '08:20', text: '跟读：Can I borrow this?'),
  ],
  scenes: <LiveclassScene>[
    LiveclassScene(
      kind: 'explain',
      title: '认识 borrow 和 return',
      narration: '这一幕里，Monica 想从 Joey 那儿借这本书。我们先学这句：Can I borrow this?',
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
        LiveclassWordCard(word: 'recommend', gloss: '推荐；安利', glyph: '荐'),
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
  focusSentenceEn: 'You become responsible, forever, for what you have tamed.',
  unitLabel: '阅读伴学 · 小王子',
  durationSec: 15 * 60,
  vocab: <LiveclassVocabItem>[
    LiveclassVocabItem(word: 'tame', gloss: '驯服；建立羁绊'),
    LiveclassVocabItem(word: 'responsible', gloss: '负责任的'),
  ],
  notes: <LiveclassNoteItem>[
    LiveclassNoteItem(timestamp: '03:00', text: '认识 tame：驯服 / 建立羁绊'),
    LiveclassNoteItem(timestamp: '07:20', text: '跟读：You become responsible…'),
  ],
  scenes: <LiveclassScene>[
    LiveclassScene(
      kind: 'explain',
      title: '认识 tame',
      narration: '狐狸教小王子：真正重要的东西，眼睛看不见。我们先抓住 tame（驯服 / 建立羁绊）。',
      demoText: 'You become responsible, forever, for what you have tamed.',
      boardCaption: '狐狸与麦田',
      wordCards: <LiveclassWordCard>[
        LiveclassWordCard(word: 'tame', gloss: '驯服；建立羁绊', glyph: '驯'),
        LiveclassWordCard(word: 'responsible', gloss: '负责任的', glyph: '责'),
      ],
    ),
    LiveclassScene(
      kind: 'shadow',
      title: '跟读关键句',
      narration: '跟读这句。可以说中文，老师会帮你落到英文。',
      demoText: 'You become responsible, forever, for what you have tamed.',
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
        LiveclassWordCard(word: 'responsible', gloss: '负责任的', glyph: '责'),
      ],
    ),
  ],
);
