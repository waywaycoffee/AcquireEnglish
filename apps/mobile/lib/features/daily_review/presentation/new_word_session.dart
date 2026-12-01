import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fsrs/fsrs.dart' as fsrs;
import 'package:go_router/go_router.dart';

import '../../learning_modules/british_ipa_course.dart';
import '../../library/presentation/library_catalog_provider.dart';
import '../../player/domain/pronunciation_assessment.dart';
import '../../player/presentation/widgets/pronunciation_assessment_dialog.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../shared/data/word_lookup_service.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/data/word_pronunciation_service.dart';
import '../../shared/domain/word_lookup_entry.dart';
import '../../words/domain/vocab_entry.dart';
import '../../words/domain/word_morphology.dart';
import '../../words/presentation/word_book_provider.dart';
import '../../words/presentation/word_clip_launch.dart';
import '../../words/presentation/widgets/phonics_syllable_blocks.dart';
import '../../authentication/presentation/account_storage.dart';
import '../../words/domain/word_review_settings.dart';
import '../../words/presentation/word_review_settings_provider.dart';
import '../data/missed_review_book.dart';
import '../data/new_word_session_draft.dart';
import '../domain/daily_review.dart';
import 'daily_review_provider.dart';
import 'review_spelling_screen.dart';
import '../../words/presentation/widgets/atlas/atlas_illustration_card.dart';
import 'widgets/new_word_expand_step.dart';
import 'widgets/new_word_fsrs_bar.dart';
import 'widgets/new_word_sentence_step.dart';
import 'widgets/rich_word_card_panel.dart';
import 'widgets/select_meaning_quiz.dart';
import '../../vocab/data/vocab_goal_store.dart';
import '../../words/presentation/widgets/atlas/atlas_media_index.dart';

class NewWordSession extends ConsumerStatefulWidget {
  const NewWordSession({required this.words, this.initialDraft, super.key});

  final List<ReviewSource> words;
  final NewWordSessionDraft? initialDraft;

  @override
  ConsumerState<NewWordSession> createState() => _NewWordSessionState();
}

class _NewWordSessionState extends ConsumerState<NewWordSession> {
  static const List<String> spareMeanings = <String>[
    '安排会议',
    '解释原因',
    '选择路线',
    '收集证据',
    '减少开支',
    '维持秩序',
    '公布结果',
    '改善环境',
  ];
  late final List<ReviewSource> words = List<ReviewSource>.of(widget.words);
  late final WordPronunciationService speech = ref.read(
    wordPronunciationServiceProvider,
  );
  late final NewWordSessionDraftStore _draftStore = NewWordSessionDraftStore(
    account: ref.read(studyAccountProvider),
  );
  final Map<String, Future<WordLookupEntry>> lookups = {};
  final Set<String> saved = {};
  final Set<String> deferred = {};
  final Map<String, List<String>> firstFoils = {};
  final Map<(String, int), List<String>> questionOptions = {};
  final Set<String> mistakes = {};
  /// Familiar via「斩」— skip 拼/句/扩 and grade easy at finish.
  final Set<String> slashed = <String>{};
  /// Words that already got one extra select pass after a wrong pick.
  final Set<String> _selectExtraDone = <String>{};
  final List<String> _selectExtraQueue = <String>[];

  /// 认 step FSRS self-grade (applied at finish, never better than later slips).
  final Map<String, fsrs.Rating> recognizeRatings = <String, fsrs.Rating>{};

  /// Words whose 拼 screen was already auto-opened this pass.
  final Set<String> _spellOpened = <String>{};
  final Map<(String, int), List<String>> _clozeOptions = {};
  int stage = 0;
  int index = 0;
  int round = 0;
  int sentenceIndex = 0;
  bool sentenceFilled = false;
  int? score;
  bool busy = false;
  bool complete = false;
  bool phonicsOpen = false;
  bool _showSelectIllustration = true;
  String? _pickedWrongOption;
  List<PronunciationPhoneResult>? phones;
  String? feedback;
  bool _speaking = false;
  bool _restored = false;

  ReviewSource get word => words[index.clamp(0, words.length - 1)];

  List<int> get _enabledStages =>
      ref.read(wordReviewSettingsProvider).enabledNewWordStageIndexes;

  List<String> get _stageLabels => _enabledStages
      .map((int i) => NewWordPipelineStep.values[i].label)
      .toList(growable: false);

  int get _routeIndex {
    final List<int> enabled = _enabledStages;
    final int at = enabled.indexOf(stage);
    if (at >= 0) return at;
    for (int i = 0; i < enabled.length; i++) {
      if (enabled[i] > stage) return i;
    }
    return enabled.isEmpty ? 0 : enabled.length - 1;
  }

  @override
  void initState() {
    super.initState();
    _restoreProgress();
    // Prefetch first few lookups so 认 is not jammed on first paint.
    for (int i = 0; i < words.length && i < 3; i++) {
      unawaited(_lookup(words[i].question));
    }
    _reresolveIllustrations(ref.read(atlasImageIndexProvider));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Pull the illustrated companion pack so every 认选拼句扩 card has art.
      unawaited(
        ref
            .read(vocabGoalProvider.notifier)
            .ensureIllustratedAtlasBookDownloaded()
            .catchError((Object _) => null),
      );
      unawaited(_play(word.question));
      unawaited(_persistProgress());
    });
  }

  /// Shared lemma→image: fill gaps from every downloaded atlas / illustrated book.
  bool _reresolveIllustrations(Map<String, String> index) {
    bool changed = false;
    for (int i = 0; i < words.length; i++) {
      final ReviewSource source = words[i];
      if (source.imageUrl.trim().isNotEmpty) continue;
      final String hit = lookupAtlasImageInIndex(source.question, index);
      if (hit.isEmpty) continue;
      words[i] = source.withImageUrl(hit);
      changed = true;
    }
    return changed;
  }

  @override
  void dispose() {
    unawaited(speech.stop());
    super.dispose();
  }

  void _restoreProgress() {
    final NewWordSessionDraft? draft = widget.initialDraft;
    if (draft == null || draft.wordKeys.isEmpty) {
      stage = _firstEnabledStage();
      return;
    }
    final List<String> keys = words.map((ReviewSource w) => w.key).toList();
    if (keys.length != draft.wordKeys.length) {
      stage = _firstEnabledStage();
      return;
    }
    for (int i = 0; i < keys.length; i++) {
      if (keys[i] != draft.wordKeys[i]) {
        stage = _firstEnabledStage();
        return;
      }
    }
    _restored = true;
    stage = draft.stage;
    index = draft.index.clamp(0, words.length - 1);
    round = draft.round.clamp(0, 1);
    deferred.addAll(draft.deferred);
    mistakes.addAll(draft.mistakes);
    saved.addAll(draft.saved);
    phonicsOpen = draft.phonicsOpen;
    sentenceIndex = draft.sentenceIndex;
    sentenceFilled = draft.sentenceFilled;
    complete = draft.complete;
    _normalizeStageToEnabled();
  }

  int _firstEnabledStage() {
    final List<int> enabled = _enabledStages;
    return enabled.isEmpty ? 0 : enabled.first;
  }

  void _normalizeStageToEnabled() {
    if (complete || stage >= 5) return;
    final List<int> enabled = _enabledStages;
    if (enabled.isEmpty) {
      stage = 5;
      return;
    }
    if (enabled.contains(stage)) return;
    final int next = enabled.firstWhere(
      (int s) => s > stage,
      orElse: () => 5,
    );
    stage = next;
    index = 0;
    round = 0;
    phonicsOpen = false;
  }

  Future<void> _persistProgress() async {
    if (complete) {
      await _draftStore.clear();
      return;
    }
    await _draftStore.save(
      NewWordSessionDraft(
        wordKeys: words.map((ReviewSource w) => w.key).toList(growable: false),
        stage: stage,
        index: index,
        round: round,
        updatedAt: DateTime.now(),
        deferred: Set<String>.of(deferred),
        mistakes: Set<String>.of(mistakes),
        saved: Set<String>.of(saved),
        phonicsOpen: phonicsOpen,
        sentenceIndex: sentenceIndex,
        sentenceFilled: sentenceFilled,
        complete: complete,
      ),
    );
  }

  void _setProgress(VoidCallback mutate) {
    setState(mutate);
    unawaited(_persistProgress());
  }

  /// 认: FSRS self-grade → remember → auto next word (no vertical swipe).
  void _rateRecognize(fsrs.Rating rating) {
    final ReviewSource source = word;
    _setProgress(() {
      recognizeRatings[source.key] = rating;
      if (rating == fsrs.Rating.again) {
        _noteWrongPick(source.key);
      }
    });
    if (index + 1 < words.length) {
      unawaited(_lookup(words[index + 1].question));
    }
    _advance();
  }

  Map<fsrs.Rating, String> _fsrsHints(ReviewSource source) {
    final ReviewRecord? record = ref.read(dailyReviewProvider).records[source.key];
    if (record == null) return const <fsrs.Rating, String>{};
    final DateTime now = ref.read(reviewClockProvider)();
    return <fsrs.Rating, String>{
      for (final fsrs.Rating r in <fsrs.Rating>[
        fsrs.Rating.hard,
        fsrs.Rating.good,
        fsrs.Rating.easy,
      ])
        r: formatFsrsDelay(record.scheduledCard(r, now).due, now),
    };
  }

  /// Interrupting speaker for 拼 (syllable / word / assemble sequence).
  Future<void> _spellSpeak(String text) async {
    try {
      await speech.stop();
      await speech.speak(text, language: 'en-US');
    } catch (_) {}
  }

  Future<void> _play(String text, {String language = 'en-US'}) async {
    if (_speaking) return;
    setState(() => _speaking = true);
    try {
      await speech.speak(text, language: language);
    } catch (_) {}
    if (mounted) setState(() => _speaking = false);
  }

  Future<WordLookupEntry> _lookup(String text) => lookups.putIfAbsent(
    text,
    () => ref
        .read(wordLookupServiceProvider)
        .lookupWord(
          rawWord: text,
          settings: ref.read(learningSettingsProvider),
        ),
  );

  void _noteWrongPick(String reviewKey) {
    final String key = reviewKey.trim();
    if (key.isEmpty) return;
    mistakes.add(key);
    unawaited(
      MissedReviewBook(account: ref.read(studyAccountProvider)).markMissed(key),
    );
  }

  Future<void> _slashFamiliar() async {
    final ReviewSource source = word;
    final String key = source.key;
    _setProgress(() {
      slashed.add(key);
      mistakes.remove(key);
      deferred.remove(key);
      _pickedWrongOption = null;
      feedback = null;
    });
    final String lemma =
        (lemmaFromReviewKey(key) ?? source.question).trim();
    if (lemma.isNotEmpty) {
      ref.read(wordBookProvider.notifier).archiveWord(lemma);
    }
    final ReviewRecord? record =
        ref.read(dailyReviewProvider).records[key];
    if (record != null && record.isNew && !saved.contains(key)) {
      try {
        await ref.read(dailyReviewProvider.notifier).grade(
              key,
              fsrs.Rating.easy,
              expectedReviews: record.reviews,
            );
        saved.add(key);
      } catch (_) {}
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已斩：熟悉词，跳过拼/句/扩')),
    );
    _advance();
  }

  void _queueSelectExtra(String reviewKey) {
    final String key = reviewKey.trim();
    if (key.isEmpty || _selectExtraDone.contains(key)) return;
    if (_selectExtraQueue.contains(key)) return;
    _selectExtraQueue.add(key);
  }

  void _advance() {
    _setProgress(() {
      feedback = null;
      phonicsOpen = false;
      phones = null;
      sentenceIndex = 0;
      sentenceFilled = false;
      score = null;
      _pickedWrongOption = null;
      if (stage == 1 &&
          mistakes.contains(word.key) &&
          !slashed.contains(word.key) &&
          !_selectExtraDone.contains(word.key)) {
        _queueSelectExtra(word.key);
      }
      if (++index < words.length) {
        _skipSlashedInLaterStages();
        return;
      }
      if (stage == 1 && _selectExtraQueue.isNotEmpty) {
        // One extra pass for words that were picked wrong this stage.
        final String key = _selectExtraQueue.removeAt(0);
        _selectExtraDone.add(key);
        final int at = words.indexWhere((ReviewSource s) => s.key == key);
        if (at >= 0) {
          index = at;
          return;
        }
      }
      index = 0;
      if (stage == 1 && round == 0) {
        round = 1;
        _selectExtraQueue.clear();
        return;
      }
      final List<int> enabled = _enabledStages;
      final int at = enabled.indexOf(stage);
      if (at >= 0 && at + 1 < enabled.length) {
        stage = enabled[at + 1];
        round = 0;
        _selectExtraQueue.clear();
        _selectExtraDone.clear();
        _skipSlashedInLaterStages();
      } else {
        stage = 5;
      }
    });
    if (stage < 5 && !deferred.contains(word.key)) {
      unawaited(_play(word.question));
    } else {
      unawaited(speech.stop());
    }
  }

  /// After「斩」, skip 拼/句/扩 for that word by jumping past it.
  void _skipSlashedInLaterStages() {
    if (stage < 2 || stage > 4) return;
    int guard = 0;
    while (guard < words.length &&
        (slashed.contains(word.key) || deferred.contains(word.key))) {
      guard += 1;
      if (++index < words.length) continue;
      index = 0;
      final List<int> enabled = _enabledStages;
      final int at = enabled.indexOf(stage);
      if (at >= 0 && at + 1 < enabled.length) {
        stage = enabled[at + 1];
        round = 0;
      } else {
        stage = 5;
        break;
      }
    }
  }

  String _meaning(ReviewSource source, WordLookupEntry? entry) {
    if (source.answer.trim().isNotEmpty) return source.answer.trim();
    return entry?.sourceLabel == '未配置' ? '' : entry?.definitionCn.trim() ?? '';
  }

  List<String> _choices(String answer) {
    final List<String> foils = firstFoils.putIfAbsent(word.key, () {
      final List<String> pool =
          <String>{
              for (final ReviewSource item in words) item.answer.trim(),
              ...spareMeanings,
            }.where((String item) => item.isNotEmpty && item != answer).toList()
            ..shuffle();
      return pool.take(6).toList();
    });
    return questionOptions.putIfAbsent((
      word.key,
      round,
    ), () => <String>[answer, ...foils.skip(round * 3).take(3)]..shuffle());
  }

  Future<void> _openSoundVideo(PronunciationPhoneResult sound) async {
    const Map<String, String> symbols = {
      'iy': 'iː',
      'ih': 'ɪ',
      'eh': 'e',
      'ae': 'æ',
      'uh': 'ʊ',
      'uw': 'uː',
      'sh': 'ʃ',
      'zh': 'ʒ',
      'ch': 'tʃ',
      'jh': 'dʒ',
      'th': 'θ',
      'dh': 'ð',
      'ng': 'ŋ',
      'hh': 'h',
      'ey': 'eɪ',
      'ay': 'aɪ',
      'oy': 'ɔɪ',
      'aw': 'aʊ',
      'ow': 'əʊ',
    };
    final String phone = sound.referencePhone.trim().toLowerCase().replaceAll(
      RegExp(r'[/\[\]0-2]'),
      '',
    );
    final BritishIpaLesson? lesson = BritishIpaCourse.lessons
        .where((lesson) => lesson.symbol == (symbols[phone] ?? phone))
        .firstOrNull;
    if (lesson == null || phone.isEmpty) {
      setState(() => feedback = '这个音素暂无对应视频，可先听整词示范。');
      return;
    }
    try {
      await speech.stop();
      if (!mounted) return;
      await ref.read(libraryCatalogProvider.notifier).ensureBritishIpaCourse();
      if (!mounted) return;
      final String id = BritishIpaCourse.episodeIdForPage(lesson.page);
      await context.push('/episodes/${Uri.encodeComponent(id)}?autoplay=1');
    } catch (_) {
      if (mounted) setState(() => feedback = '音标视频暂不可用，请重试。');
    }
  }

  Future<void> _assess(String text, {required bool spelling}) async {
    await speech.stop();
    if (!mounted) return;
    await showPronunciationAssessmentDialog(
      context,
      target: PronunciationAssessmentTarget.wordOnly(text),
      episodeId: null,
      onResult: (PronunciationAssessmentResult result) {
        if (!mounted) return;
        setState(() {
          score = result.scoreForReference(text);
          if (spelling) {
            phones = [
              for (final PronunciationWordResult item in result.words)
                ...item.phones,
            ];
            if (score == null || phones!.isEmpty) {
              feedback = '本次未获取音素评分，请重试。';
            } else if (!_pronunciationPassed) {
              feedback = '听示范后，再跟读一遍。';
              _noteWrongPick(word.key);
            } else {
              feedback = null;
            }
          }
        });
      },
    );
  }

  bool get _pronunciationPassed =>
      (score ?? 0) >= 60 &&
      (phones?.isNotEmpty ?? false) &&
      phones!.every(
        (PronunciationPhoneResult phone) =>
            phone.accuracy != null && phone.accuracy! >= 60,
      );

  Future<void> _spell(String meaning, {bool advanceOnPass = false}) async {
    final bool full = ref.read(wordReviewSettingsProvider).requireSpelling;
    final ReviewSource source = word;
    final SpellStageResult? result = await Navigator.of(context).push(
      MaterialPageRoute<SpellStageResult>(
        builder: (_) => ReviewSpellingScreen(
          word: source.question,
          meaning: meaning,
          fillMissingLetters: !full,
          imageUrl: source.imageUrl,
          clipLabel: source.sourceLabel,
          clipSentence: source.english.isNotEmpty
              ? source.english
              : (source.exampleEn.isNotEmpty ? source.exampleEn : ''),
          showPhonics: true,
          onListen: () => unawaited(_play(source.question)),
          onSpeakSegment: _spellSpeak,
          onLaunchClip: () => unawaited(
            launchWordClipForCard(
              context,
              ref,
              word: source.question,
              source: source,
            ),
          ),
        ),
      ),
    );
    if (!mounted || result == null) return;
    _setProgress(() {
      phonicsOpen = result.rating != fsrs.Rating.again;
      if (result.hadMistake) _noteWrongPick(word.key);
    });
    if (advanceOnPass && phonicsOpen) {
      // Reveal + phonics assemble already ran inside the spelling screen.
      _advance();
    }
  }

  Future<void> _finish() async {
    if (busy) return;
    setState(() {
      busy = true;
      feedback = null;
    });
    try {
      for (final ReviewSource source in words) {
        if (!mounted) return;
        final ReviewRecord? record = ref
            .read(dailyReviewProvider)
            .records[source.key];
        if (record == null ||
            !record.isNew ||
            saved.contains(source.key) ||
            deferred.contains(source.key))
          continue;
        final fsrs.Rating rating = slashed.contains(source.key)
            ? fsrs.Rating.easy
            : mistakes.contains(source.key)
                ? fsrs.Rating.again
                : (recognizeRatings[source.key] ?? fsrs.Rating.good);
        await ref
            .read(dailyReviewProvider.notifier)
            .grade(
              source.key,
              rating,
              expectedReviews: record.reviews,
            );
        saved.add(source.key);
      }
      if (mounted) {
        setState(() => complete = true);
        unawaited(_draftStore.clear());
      }
    } catch (_) {
      if (mounted) setState(() => feedback = '部分进度未保存，请重试。');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<Map<String, String>>(atlasImageIndexProvider, (_, Map<String, String> next) {
      if (_reresolveIllustrations(next) && mounted) setState(() {});
    });
    final List<String> labels = _stageLabels;
    final int routeIndex = _routeIndex;
    // Keep stage aligned if user toggled steps mid-session.
    if (!complete && stage < 5 && !_enabledStages.contains(stage)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _setProgress(_normalizeStageToEnabled);
      });
    }
    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: _StageRouteBar(
            stages: labels,
            current: routeIndex,
            complete: complete || stage >= 5,
          ),
        ),
        if (_restored)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              '已恢复上次进度',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: AppDesignTokens.brandGreen,
              ),
            ),
          ),
        Expanded(
          child: complete || stage >= 5
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text('今日新学完成 · ${saved.length} 个词'),
                      if (!complete) ...<Widget>[
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: busy ? null : _finish,
                          child: const Text('完成并保存'),
                        ),
                      ],
                    ],
                  ),
                )
              : stage == 0
              ? Column(
                  children: <Widget>[
                    Expanded(
                      child: KeyedSubtree(
                        key: ValueKey<String>('recognize-${word.key}'),
                        child: FutureBuilder<WordLookupEntry>(
                          future: _lookup(word.question),
                          builder: (_, snapshot) =>
                              _wordCard(word, snapshot.data),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                      child: NewWordFsrsBar(
                        hints: _fsrsHints(word),
                        onRate: _rateRecognize,
                      ),
                    ),
                  ],
                )              : ListView(
                  key: ValueKey((stage, index, round, sentenceIndex)),
                  padding: const EdgeInsets.all(20),
                  children: [
                    if (stage != 1)
                      Text('${index + 1} / ${words.length}'),
                    FutureBuilder<WordLookupEntry>(
                      future: _lookup(word.question),
                      builder: (_, snapshot) => _exercise(snapshot.data),
                    ),
                    if (stage != 1)
                      if (feedback case final String message) Text(message),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _wordCard(ReviewSource source, WordLookupEntry? entry) {
    final String meaning = _meaning(source, entry);
    final String letterCase = ref.watch(learningSettingsProvider).subtitleLetterCase;
    // Prefer syllabus CEFR / atlas badge over public-lexicon 小学/中学 bands.
    final String level = source.levelLabel.trim().isNotEmpty
        ? source.levelLabel.trim()
        : (entry?.level?.trim() ?? '');
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: Column(
        children: <Widget>[
          Text(
            '认 · ${words.indexOf(source) + 1} / ${words.length} · 自评后自动下一词',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppDesignTokens.textSecondary,
            ),
          ),
          const SizedBox(height: 6),
          Expanded(
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) {
                // Hero + tab bar ≈ 120; FSRS bar sits below the card.
                final double tabH =
                    (constraints.maxHeight - 120).clamp(200.0, 440.0);
                return RichWordCardPanel(
                  source: source,
                  revealed: true,
                  answer: meaning.isEmpty ? source.answer : meaning,
                  speaking: _speaking,
                  onReveal: () {},
                  showRevealControls: false,
                  tabViewHeight: tabH,
                  ipa: entry?.phonetic.trim() ?? '',
                  cefr: level,
                  shadowingStatLabel: source.hasLearnedEncounter
                      ? '跟读场景 · ${source.sourceLabel}'
                      : '',
                  onSpeakWord: () => _play(source.question),
                  onSpeakWordLocale: (String locale) =>
                      _play(source.question, language: locale),
                  onSpeakSentence: () => _play(
                    source.english.isNotEmpty
                        ? source.english
                        : (entry?.exampleSentenceEn ?? source.question),
                  ),
                  onSpeakText: (String text) => _play(text),
                  onLaunchClip: () => unawaited(
                    launchWordClipForCard(
                      context,
                      ref,
                      word: source.question,
                      source: source,
                    ),
                  ),
                  onAssessPronunciation: () =>
                      unawaited(_assess(source.question, spelling: false)),
                  onSpellPractice: () => unawaited(_spell(meaning)),
                  letterCase: letterCase,
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _exercise(WordLookupEntry? entry) {
    final String meaning = _meaning(word, entry);
    if (deferred.contains(word.key) || slashed.contains(word.key)) {
      return TextButton(onPressed: _advance, child: const Text('已跳过，继续'));
    }
    if (stage == 1) {
      return SelectMeaningQuiz(
        word: word.question,
        ipa: entry?.phonetic.trim() ?? '',
        meaning: meaning,
        options: meaning.isEmpty ? const <String>[] : _choices(meaning),
        round: round,
        totalRounds: 2,
        index: index,
        total: words.length,
        showIllustration: _showSelectIllustration,
        imageUrl: word.imageUrl,
        wrongHint: _pickedWrongOption == null
            ? null
            : '再想一想 · 可听发音后重选',
        pickedWrong: _pickedWrongOption,
        onToggleIllustration: (bool on) =>
            setState(() => _showSelectIllustration = on),
        onSpeakUk: () => unawaited(_play(word.question, language: 'en-GB')),
        onSpeakUs: () => unawaited(_play(word.question, language: 'en-US')),
        onPick: (String option) {
          if (option == meaning) {
            _advance();
          } else {
            _setProgress(() {
              _noteWrongPick(word.key);
              _pickedWrongOption = option;
              feedback = null;
            });
          }
        },
        onSlash: () => unawaited(_slashFamiliar()),
        onRetryHint: () {
          setState(() => _pickedWrongOption = null);
          unawaited(_play(word.question));
        },
      );
    }
    if (stage == 2) return _spellStage(entry, meaning);
    if (stage == 3) return _sentences(entry);
    return NewWordExpandStep(
      word: word.question,
      imageUrl: word.imageUrl,
      onDone: _advance,
      onSpeak: (String text) => unawaited(_play(text)),
    );
  }

  /// 拼: opens the inline-blank spelling screen (03a → 03b) per word.
  Widget _spellStage(WordLookupEntry? entry, String meaning) {
    final String spellKey = '${word.key}#spell';
    final bool ready = meaning.isNotEmpty || entry != null;
    if (ready && !_spellOpened.contains(spellKey)) {
      _spellOpened.add(spellKey);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || stage != 2) return;
        unawaited(_spell(meaning, advanceOnPass: true));
      });
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          '拼 · 听音拼写',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w900,
            color: AppDesignTokens.textPrimary,
          ),
        ),
        const SizedBox(height: 10),
        AtlasIllustrationCard(
          word: word.question,
          imageUrl: word.imageUrl,
          gloss: '',
          showWord: false,
          showScenarioChrome: true,
          height: 148,
        ),
        const SizedBox(height: 12),
        if (meaning.isNotEmpty)
          Text(
            meaning,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: AppDesignTokens.textPrimary,
            ),
          ),
        const SizedBox(height: 14),
        if (phonicsOpen)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: AppDesignTokens.successSoft,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              '拼写过关',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontWeight: FontWeight.w800,
                color: AppDesignTokens.brandGreenDark,
              ),
            ),
          ),
        FilledButton.icon(
          onPressed: () =>
              unawaited(_spell(meaning, advanceOnPass: true)),
          icon: const Icon(Icons.edit_rounded),
          label: Text(phonicsOpen ? '再拼一次' : '开始拼写'),
        ),
        TextButton(
          onPressed: _advance,
          child: Text(
            phonicsOpen ? '下一词' : '跳过本词',
            style: TextStyle(color: AppDesignTokens.textSecondary),
          ),
        ),
      ],
    );
  }

  Widget _sentences(WordLookupEntry? entry) {
    final RegExp target = RegExp(
      '\\b${RegExp.escape(word.question)}\\b',
      caseSensitive: false,
    );
    final List<(String, String)> sentences = <(String, String)>[];
    final Set<String> seen = <String>{};
    void add(String en, String zh) {
      final String text = en.trim();
      if (text.isEmpty || !target.hasMatch(text) || !seen.add(text)) return;
      sentences.add((text, zh.trim()));
    }

    add(word.english, word.chinese);
    add(word.exampleEn, word.exampleZh);
    for (final ReviewSourceLink link in word.relatedSources) {
      add(link.english, link.chinese);
    }
    if (entry != null) add(entry.exampleSentenceEn, entry.exampleSentenceCn);
    if (sentences.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          AtlasIllustrationCard(
            word: word.question,
            imageUrl: word.imageUrl,
            gloss: '',
            showWord: false,
            showScenarioChrome: true,
            height: 148,
          ),
          const SizedBox(height: 14),
          Text(
            '暂无可练原句',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppDesignTokens.textSecondary),
          ),
          TextButton(onPressed: _advance, child: const Text('继续')),
        ],
      );
    }
    final List<(String, String)> picked = sentences.take(5).toList();
    final int at = sentenceIndex.clamp(0, picked.length - 1);
    final (String, String) current = picked[at];
    final List<String> options = _clozeOptions.putIfAbsent(
      (word.key, at),
      () => buildClozeOptions(
        word.question,
        pool: <String>[for (final ReviewSource s in words) s.question],
        seed: at + index,
      ),
    );
    void next() {
      if (at + 1 >= picked.length) {
        _advance();
      } else {
        _setProgress(() {
          sentenceIndex = at + 1;
          sentenceFilled = false;
          score = null;
          _pickedWrongOption = null;
          feedback = null;
        });
      }
    }

    return NewWordSentenceStep(
      word: word.question,
      imageUrl: word.imageUrl,
      sentenceEn: current.$1,
      sentenceZh: current.$2,
      targetPattern: target,
      options: options,
      filled: sentenceFilled,
      wrongPick: _pickedWrongOption,
      sentenceIndex: at,
      sentenceCount: picked.length,
      score: score,
      onSpeak: () => unawaited(_play(current.$1)),
      onShadow: () => unawaited(_assess(current.$1, spelling: false)),
      onConfirm: (String option) {
        if (option.toLowerCase() == word.question.toLowerCase()) {
          _setProgress(() {
            sentenceFilled = true;
            _pickedWrongOption = null;
            feedback = null;
          });
          unawaited(_play(current.$1));
        } else {
          _setProgress(() {
            _noteWrongPick(word.key);
            _pickedWrongOption = option;
            feedback = '选错了，再想想语境。';
          });
        }
      },
      onContinue: next,
      onSkip: next,
    );
  }
}
/// Visual route for 认→选→拼→句→扩 (done / current / locked) — no status text.
class _StageRouteBar extends StatelessWidget {
  const _StageRouteBar({
    required this.stages,
    required this.current,
    required this.complete,
  });

  final List<String> stages;
  final int current;
  final bool complete;

  @override
  Widget build(BuildContext context) {
    final Color accent = AppDesignTokens.brandGreen;
    final Color muted = AppDesignTokens.textSecondary.withValues(alpha: 0.45);
    final Color line = AppDesignTokens.borderGray.withValues(alpha: 0.55);
    return Semantics(
      label: '学习路线，当前第 ${complete ? stages.length : current + 1} 步',
      child: Row(
        children: <Widget>[
          for (int i = 0; i < stages.length; i++) ...<Widget>[
            if (i > 0)
              Expanded(
                child: Container(
                  height: 3,
                  margin: const EdgeInsets.only(bottom: 18),
                  decoration: BoxDecoration(
                    color: complete || i <= current ? accent : line,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
            _StageNode(
              label: stages[i],
              done: complete || i < current,
              active: !complete && i == current,
              accent: accent,
              muted: muted,
            ),
          ],
        ],
      ),
    );
  }
}

class _StageNode extends StatelessWidget {
  const _StageNode({
    required this.label,
    required this.done,
    required this.active,
    required this.accent,
    required this.muted,
  });

  final String label;
  final bool done;
  final bool active;
  final Color accent;
  final Color muted;

  @override
  Widget build(BuildContext context) {
    final Color ring = active
        ? accent
        : (done ? accent.withValues(alpha: 0.75) : muted);
    final Color fill = active
        ? accent.withValues(alpha: 0.16)
        : (done
            ? AppDesignTokens.successSoft
            : AppDesignTokens.appWhite);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          width: active ? 34 : 28,
          height: active ? 34 : 28,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: fill,
            border: Border.all(color: ring, width: active ? 2.5 : 1.5),
            boxShadow: active
                ? <BoxShadow>[
                    BoxShadow(
                      color: accent.withValues(alpha: 0.28),
                      blurRadius: 10,
                      spreadRadius: 1,
                    ),
                  ]
                : null,
          ),
          child: Center(
            child: done && !active
                ? Icon(Icons.check_rounded, size: 16, color: accent)
                : Container(
                    width: active ? 10 : 8,
                    height: active ? 10 : 8,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: active ? accent : muted,
                    ),
                  ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: active ? FontWeight.w800 : FontWeight.w700,
            color: active
                ? accent
                : (done
                    ? AppDesignTokens.textPrimary
                    : AppDesignTokens.textSecondary),
          ),
        ),
      ],
    );
  }
}
