part of 'reading_companion_screen.dart';

/// The lesson persists across page changes. Only a new round recreates the
/// speaking screen, so flipping through the source never resets a question.
class BookLessonRoom extends ConsumerStatefulWidget {
  const BookLessonRoom({
    super.key,
    required this.id,
    required this.title,
    required this.level,
    required this.pages,
    this.chineseTeacher = false,
    this.preparedCourse,
    this.minutes = defaultTutorMinutes,
    required this.book,
  });
  final String id;
  final bool chineseTeacher;
  final PreparedBookLesson? preparedCourse;
  final int minutes;
  final String title;
  final String level;
  final List<String> pages;
  final CompanionBook book;
  @override
  ConsumerState<BookLessonRoom> createState() => _BookLessonRoomState();
}

class _BookLessonRoomState extends ConsumerState<BookLessonRoom> {
  late final String _scope;
  late final BookLessonMemory _memory;
  late final String _fingerprint;
  ReadingProfile _profile = const ReadingProfile.empty();
  late final List<String> _pages;
  BookLesson? _lesson;
  int _index = 0;
  int _courseMinutes = defaultTutorMinutes;
  List<String> _courseReview = const <String>[];
  bool _empty = false;
  String? _warning;

  @override
  void initState() {
    super.initState();
    _scope = bookLessonScope(ref);
    _pages = List<String>.of(widget.pages);
    unawaited(_prepare());
  }

  bool get _active => mounted && _scope == bookLessonScope(ref);

  Future<void> _prepare() async {
    // Bound on-device OCR to a few representative pages of image-only books.
    final int n = _pages.length;
    if (widget.preparedCourse == null &&
        n > 0 &&
        _pages.where(usablePageText).length < 2) {
      final Set<int> candidates = <int>{
        if (n <= 4) 0,
        for (int i = 1; i <= 5; i++) ((n - 1) * i / 6).round(),
        if (n <= 6) n - 1,
      };
      for (final int i in candidates) {
        if (!_active) return;
        if (usablePageText(_pages[i])) continue;
        try {
          final String page = await widget.book
              .textAt(i)
              .timeout(const Duration(seconds: 3));
          _pages[i] = companionBookText(
            page
                .split('\n')
                .where((String s) => !RegExp('[一-龥]').hasMatch(s))
                .join(' '),
            title: widget.title,
          );
        } catch (_) {
          // Unavailable pages cannot supply a question or its evidence.
        }
      }
    }
    if (!_active) return;
    _fingerprint =
        widget.preparedCourse?.fingerprint ??
        bookLessonFingerprint(_pages, widget.level);
    _memory = BookLessonMemory(
      scope: _scope,
      bookId: widget.id,
      fingerprint: _fingerprint,
    );
    final Map<String, dynamic>? previous = await _memory.read();
    if (!_active) return;
    _profile = await ReadingLearningMemory(scope: _scope).load();
    if (_active) _open(previous);
  }

  void _open(Map<String, dynamic>? previous) {
    final bool resume = previous != null && previous['done'] != true;
    final int round =
        (previous?['round'] as int? ?? 0) +
        (previous != null && !resume ? 1 : 0);
    if (!resume && previous != null && previous['weak'] is List<Object?>) {
      previous = <String, dynamic>{
        ...previous,
        'weak': (previous['weak'] as List<Object?>)
            .whereType<String>()
            .where((String word) => !_profile.hasSchedule(word))
            .toList(),
      };
    }
    final PreparedBookLesson? course = widget.preparedCourse;
    final List<String> review = <String>{
      ..._profile.reviewWords(_pages),
      ...?(previous?['weak'] as List<Object?>?)?.whereType<String>(),
    }.take(24).toList();
    // Resume the exact sampled plan even when FSRS or the timer changes.
    // The room timer always observes the child's current time limit.
    final int? saved = previous?['courseMinutes'] as int?;
    _courseMinutes =
        resume && saved != null && tutorMinuteChoices.contains(saved)
        ? saved
        : widget.minutes;
    _courseReview = resume
        ? (previous?['courseReview'] as List<Object?>?)
                  ?.whereType<String>()
                  .toList() ??
              const <String>[]
        : review;
    final BookLessonPlan plan =
        course?.build(
          minutes: _courseMinutes,
          variation: round,
          reviewWords: _courseReview,
        ) ??
        BookLessonPlan.build(
          title: widget.title,
          level: widget.level,
          pages: _pages,
          variation: round,
          reviewWords: resume
              ? <String>[
                  if (previous?['example'] case final String word
                      when word.isNotEmpty)
                    word,
                ]
              : review,
        );
    if (plan.scenes.isEmpty) {
      setState(() => _empty = true);
      return;
    }
    final BookLesson lesson = BookLesson(
      plan: plan,
      chineseTeacher: widget.chineseTeacher,
      title: widget.title,
      level: widget.level,
      round: round,
      previous: previous,
      resume: resume,
    );
    setState(() {
      _lesson = lesson;
      _index = lesson.pageIndex;
    });
    widget.book.onPageChanged(_index);
    unawaited(_save(lesson));
  }

  void _goTo(int index) {
    if (!_active || index < 0 || index >= _pages.length || index == _index) {
      return;
    }
    setState(() => _index = index);
    widget.book.onPageChanged(index);
  }

  Future<void> _save(BookLesson lesson) async {
    if (!_active || lesson != _lesson) return;
    final LessonMistake? mistake = lesson.mistake;
    final Future<void> checkpoint = _memory.save(<String, dynamic>{
      ...lesson.snapshot(),
      if (lesson.plan.prepared) ...<String, dynamic>{
        'courseMinutes': _courseMinutes,
        'courseReview': _courseReview,
      },
    });
    if (mistake != null) {
      final BookCheck c = mistake.check;
      unawaited(
        saveBookLessonMistake(
          ref,
          bookId: widget.id,
          title: widget.title,
          question: c.question,
          answer: mistake.answer,
          correct: c.options[c.correctIndex],
          evidence: c.evidence,
          word: c.word,
        ).catchError((Object e) {
          if (_active) setState(() => _warning = '本次错题未能完整保存到复习记录');
        }),
      );
    }
    try {
      await checkpoint;
    } catch (_) {
      if (_active) setState(() => _warning = '这次进度暂时没能保存');
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(authSessionProvider);
    final BookLesson? lesson = _lesson;
    if (!_active || _empty || lesson == null) {
      final bool loading = _active && !_empty;
      return Scaffold(
        appBar: AppBar(title: const Text('整本伴读')),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (loading) ...<Widget>[
                const CircularProgressIndicator(),
                const SizedBox(height: 18),
                const Text('正在找故事里的关键句…'),
              ] else ...<Widget>[
                Text(_empty ? '暂时没找到可用的英文原文' : '账号已切换，请重新打开绘本'),
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('回到绘本'),
                ),
              ],
            ],
          ),
        ),
      );
    }
    return ReadingCompanionScreen(
      key: ObjectKey(lesson),
      lesson: lesson,
      pictureBookId: widget.id,
      learningSession: companionKey(<String>[
        widget.id,
        _fingerprint,
        lesson.round.toString(),
      ]),
      initialProfile: _profile,
      onProfileChanged: (ReadingProfile profile) {
        if (_active && lesson == _lesson) _profile = profile;
      },
      onLessonTurn: () {
        if (_active) {
          _goTo(lesson.pageIndex);
          unawaited(_save(lesson));
        }
      },
      onNewLesson: () {
        if (_active) _open(lesson.snapshot());
      },
      lessonWarning: _warning,
      lastTextPage: lesson.plan.prepared
          ? _pages.lastIndexWhere((String page) => page.isNotEmpty)
          : null,
      conversation: true,
      materialId: widget.id,
      materialType: 'tapbook',
      level: widget.level,
      source: widget.title,
      page: widget.book.pageAt(_index),
      book: CompanionBook(
        index: _index,
        length: _pages.length,
        pageAt: widget.book.pageAt,
        isCreditsPage: widget.book.isCreditsPage,
        textAt: (int i) => !lesson.plan.prepared && _pages[i].isEmpty
            ? widget.book.textAt(i)
            : Future<String>.value(_pages[i]),
        onPageChanged: _goTo,
      ),
      chunkText: _pages[_index],
    );
  }
}

class _LessonProgress extends StatelessWidget {
  const _LessonProgress(
    this.lesson,
    this.color,
    this.ink, {
    this.free = false,
    this.warmup = false,
    this.toggle,
  });
  final bool free;
  final bool warmup;
  final VoidCallback? toggle;
  final BookLesson lesson;
  final Color color;
  final Color ink;
  @override
  Widget build(BuildContext context) {
    final List<String> phases = <String>[
      '读故事',
      '说想法',
      if (lesson.words.isNotEmpty) '练词句',
      if (lesson.plan.checks.isNotEmpty) '小测',
      '说收获',
    ];
    final int current = lesson.finished
        ? phases.length
        : phases.indexWhere((String s) => lesson.label.startsWith(s));
    return Semantics(
      label: phases.join('，'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 11, 18, 6),
        child: Row(
          children: <Widget>[
            Icon(
              lesson.finished
                  ? Icons.check_circle_rounded
                  : warmup
                  ? Icons.landscape_rounded
                  : Icons.auto_stories_rounded,
              size: 17,
              color: color,
            ),
            const SizedBox(width: 7),
            Flexible(
              flex: 3,
              child: Text(
                free
                    ? '课堂已暂停'
                    : warmup
                    ? '看图热身'
                    : lesson.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  color: ink,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 3,
              child: Row(
                children: <Widget>[
                  for (int i = 0; i < phases.length; i++)
                    Expanded(
                      child: Container(
                        margin: const EdgeInsets.only(right: 4),
                        height: 5,
                        decoration: BoxDecoration(
                          color: i < current
                              ? color
                              : i == current
                              ? const Color(0xffe6a444)
                              : color.withValues(alpha: .17),
                          borderRadius: BorderRadius.circular(5),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            if (!lesson.finished)
              TextButton.icon(
                onPressed: toggle,
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  foregroundColor: color,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: const Size(0, 36),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  backgroundColor: color.withValues(alpha: .09),
                ),
                icon: Icon(
                  free ? Icons.reply_rounded : Icons.forum_outlined,
                  size: 15,
                ),
                label: Text(
                  free ? '回课堂' : '自由聊',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            if (lesson.round > 0 &&
                MediaQuery.sizeOf(context).width >= 345) ...<Widget>[
              const SizedBox(width: 5),
              Text(
                '第 ${lesson.round + 1} 遍',
                style: TextStyle(
                  color: color,
                  fontWeight: FontWeight.w600,
                  fontSize: 12,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _LessonRecap extends StatelessWidget {
  const _LessonRecap(this.lesson, this.restart, this.review);
  final BookLesson lesson;
  final VoidCallback? restart;
  final VoidCallback? review;

  void _showReview(BuildContext context) {
    final Set<String> weak = lesson.weak
        .map((String w) => w.toLowerCase())
        .toSet();
    final List<BookPrompt> topics = lesson.plan.scenes;
    final Set<String> seen = <String>{};
    final List<({int page, String word, String sentence, String note})> cards =
        [
          for (final BookCheck check in lesson.plan.checks)
            if (weak.contains(check.word.toLowerCase()) &&
                seen.add(check.evidence))
              (
                page: check.pageIndex,
                word: check.word,
                sentence: check.evidence,
                note: check.explanation?.zh ?? '',
              ),
          for (final BookPrompt topic in topics)
            if (seen.add(topic.sentence))
              (
                page: topic.pageIndex,
                word: topic.word,
                sentence: topic.sentence,
                note: topic.teaching?.explanation.zh ?? '',
              ),
        ];
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (BuildContext sheet) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheet).height * .72,
          ),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            children: <Widget>[
              Text(lesson.title, style: Theme.of(sheet).textTheme.titleLarge),
              const SizedBox(height: 8),
              const Text('先试着回忆这一页，再展开看原句和讲解。'),
              for (final card in cards)
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  leading: Icon(
                    weak.contains(card.word.toLowerCase())
                        ? Icons.replay_rounded
                        : Icons.book_outlined,
                  ),
                  title: Text('第 ${card.page + 1} 页  ·  ${card.word}'),
                  children: <Widget>[
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(card.sentence),
                      subtitle: Text(card.note),
                    ),
                  ],
                ),
              if (lesson.plan.reflection
                  case final LessonText reflection) ...<Widget>[
                const SizedBox(height: 14),
                Text(
                  reflection.zh,
                  style: Theme.of(sheet).textTheme.titleMedium,
                ),
                Text(reflection.en),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final List<String> words = lesson.words
        .map((BookPrompt p) => p.word)
        .toList();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          lesson.attempts > 0
              ? '小测首答正确  ${lesson.correct} / ${lesson.attempts}'
              : '完成本轮伴读',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        if (lesson.skipped > 0) Text('跳过或听示范 ${lesson.skipped} 题，未计分'),
        if (lesson.weak.isNotEmpty)
          Text('再练一练  ${lesson.weak.join(' · ')}')
        else if (words.isNotEmpty)
          Text('本课词汇  ${words.join(' · ')}'),
        const SizedBox(height: 8),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          children: <Widget>[
            if (lesson.plan.prepared)
              FilledButton.tonalIcon(
                onPressed: () => _showReview(context),
                icon: const Icon(Icons.menu_book_outlined),
                label: const Text('课后复习单'),
              ),
            if (lesson.correct < lesson.attempts && review != null)
              FilledButton.tonal(onPressed: review, child: const Text('复习这本书')),
            if (restart != null)
              OutlinedButton(onPressed: restart, child: const Text('再读一遍')),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('回到绘本'),
            ),
          ],
        ),
      ],
    );
  }
}
