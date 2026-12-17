import '../../exam/data/exam_error_book_store.dart';
import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../phrases/data/chunk_library.dart';
import 'package:fsrs/fsrs.dart' as fsrs;
import 'package:hive_ce/hive.dart';

import '../../authentication/presentation/account_storage.dart';
import '../../authentication/presentation/auth_session.dart';
import '../../avatar/presentation/avatar_provider.dart';
import '../../exam/domain/exam_fsrs.dart';
import '../../exam/domain/exam_profile.dart';
import '../../exam/presentation/exam_profile_provider.dart';
import '../../library/presentation/library_catalog_provider.dart';
import '../../membership/presentation/pro_member_badge.dart';
import '../../phrases/presentation/phrase_book_provider.dart';
import '../../reading/presentation/reading_library_provider.dart';
import '../../season/data/season_reporter.dart';
import '../../sync/data/acquire_api_client.dart';
import '../../sync/presentation/user_assets_provider.dart';
import '../../vocab/data/vocab_chunk_mastery_store.dart';
import '../../vocab/data/vocab_goal_store.dart';
import '../../words/domain/sm2_scheduler.dart';
import '../../words/domain/syllabus_book.dart';
import '../../words/domain/word_review_settings.dart';
import '../../word_guard/presentation/word_guard_collectibles_provider.dart';
import '../../words/presentation/syllabus_books_provider.dart';
import '../../words/presentation/vocabulary_placement_provider.dart';
import '../../words/presentation/word_book_provider.dart';
import '../../words/presentation/widgets/atlas/atlas_media_index.dart';
import '../../words/presentation/word_review_settings_provider.dart';
import '../data/memory_item_store.dart';
import '../data/missed_review_book.dart';
import '../data/word_encounter_store.dart';
import '../domain/daily_review.dart';
import '../domain/memory_ingest.dart';
import '../domain/memory_item.dart';
import '../domain/vocab_unified_queue.dart';

final Provider<DateTime Function()> reviewClockProvider =
    Provider<DateTime Function()>((Ref ref) => DateTime.now);
final Provider<ReviewRepository> reviewRepositoryProvider =
    Provider<ReviewRepository>(
      (Ref ref) => ReviewRepository(account: ref.watch(studyAccountProvider)),
    );

class ReviewRepository {
  ReviewRepository({this.account = ''});
  final String account;
  static const String storageKey = 'daily_review_fsrs_v1';
  String? _memory;
  DailyReviewState load() {
    final String? raw = Hive.isBoxOpen('prefs')
        ? readStudyStorage(storageKey, account)
        : _memory;
    if (raw == null) return const DailyReviewState();
    return DailyReviewState.fromJson(
      Map<String, dynamic>.from(jsonDecode(raw) as Map<String, dynamic>),
    );
  }

  Future<void> save(DailyReviewState value) async {
    final String encoded = jsonEncode(value.toJson());
    if (Hive.isBoxOpen('prefs')) {
      await Hive.box<String>(
        'prefs',
      ).put(studyStorageKey(storageKey, account), encoded);
    } else {
      _memory = encoded;
    }
  }
}

final Provider<List<ReviewSource>>
reviewSourcesProvider = Provider<List<ReviewSource>>((Ref ref) {
  final List<WordPracticeMode> modes =
      ref.watch(wordReviewSettingsProvider).orderedModes;
  final List<WordEntry> allEntries = ref.watch(wordBookProvider);
  final Set<String> completedEpisodeIds = <String>{
    for (final course in ref.watch(libraryCatalogProvider))
      for (final ep in course.episodes)
        if (ep.completed && ep.id.trim().isNotEmpty) ep.id.trim(),
  };
  final Set<String> completedReadingIds = <String>{
    for (final e in ref.watch(readingLibraryProvider).progress.entries)
      if (e.value.completed || e.value.percent >= 0.95) e.key,
  };
  final List<WordEntry> words = allEntries
      .where((WordEntry word) => word.isSchedulable)
      .toList();
  // Lemmas already claimed by the word book — including 斩掉/归档 favorites —
  // must not re-enter as 词书「新学」cards.
  final Set<String> coveredLemmas = <String>{
    for (final WordEntry word in allEntries)
      if (word.favorite ||
          word.occurrences.isNotEmpty ||
          word.scheduleStatus == VocabScheduleStatus.archived ||
          word.mastery == WordMastery.known ||
          word.mastery == WordMastery.mastered)
        normalizeWord(word.word),
  }..remove('');
  final List<PhraseEntry> phrases =
      <PhraseEntry>[
        ...ref.watch(phraseBookProvider).where(
              (PhraseEntry p) => !p.archived,
            ),
      ]..sort(
        (PhraseEntry a, PhraseEntry b) =>
            (a.collectedAt ?? '').compareTo(b.collectedAt ?? ''),
      );
  final SyllabusBooksState syllabus = ref.watch(syllabusBooksProvider);
  final ExamProfile examProfile = ref.watch(examProfileProvider);
  final SyllabusBook? activeBook = syllabus.activeBook;
  final SyllabusBook? sceneMemory = syllabus.bookById(kSceneMemoryBookId);
  final bool sceneMemoryFsrs = isProMembership(
    ref.watch(userAssetsProvider).asData?.value?.activeMembership,
  );
  final Iterable<SyllabusBook> syllabusBooksForReview = () {
    // 《情景记忆》(favorites mirror) + chosen system book both feed the plan.
    // Favorite WordEntry cards still lead; coveredLemmas avoids duplicate cards.
    // FSRS for 《情景记忆》 itself is 高级会员. Syllabus books stay unlimited.
    final List<SyllabusBook> books = <SyllabusBook>[
      if (sceneMemoryFsrs &&
          sceneMemory != null &&
          sceneMemory.words.isNotEmpty)
        sceneMemory,
      if (activeBook != null && !isSceneMemoryBookId(activeBook.id)) activeBook,
    ];
    if (books.isEmpty) return const <SyllabusBook>[];
    if (examProfile.hasExamTarget) {
      final List<SyllabusBook> matched = filterSyllabusForExam(
        books,
        examProfile.family,
      );
      // Keep scene memory even when exam tags do not match SCENE.
      final bool hasScene =
          matched.any((SyllabusBook b) => isSceneMemoryBookId(b.id));
      if (matched.isEmpty) return books;
      if (!sceneMemoryFsrs ||
          hasScene ||
          sceneMemory == null ||
          sceneMemory.words.isEmpty) {
        return matched;
      }
      return <SyllabusBook>[sceneMemory, ...matched];
    }
    return books;
  }();
  final Set<String> scheduledOrArchivedLemmas = <String>{
    for (final WordEntry word in allEntries)
      if (word.isSchedulable ||
          word.scheduleStatus == VocabScheduleStatus.archived)
        normalizeWord(word.word),
  };
  bool includeBookCard(SyllabusBook book, SyllabusWord entry) {
    final String lemma = normalizeWord(entry.word);
    if (scheduledOrArchivedLemmas.contains(lemma)) return false;
    // Known-only word-book entries have no schedule of their own. Keep the
    // studied syllabus card reachable for the current book.
    if (syllabus.learnedByBook[book.id]?.contains(lemma) ?? false) return true;
    return !coveredLemmas.contains(lemma);
  }

  final Map<String, String> bookLabelByLemma = <String, String>{};
  final _AtlasVariantMap<SyllabusWord> atlasByLemma =
      _AtlasVariantMap<SyllabusWord>();
  final _AtlasVariantMap<String> atlasBadgeByLemma = _AtlasVariantMap<String>();
  // Labels come from books in today's review set…
  for (final SyllabusBook book in syllabusBooksForReview) {
    final String label = '${book.title} · ${book.examTag}';
    for (final SyllabusWord entry in book.words) {
      final String lemma = normalizeWord(entry.word);
      bookLabelByLemma.putIfAbsent(lemma, () => label);
    }
  }
  // …but illustrations must come from *any* downloaded Word Atlas / illustrated
  // book. Otherwise favorite cards stay blank when active book is 高考核心.
  for (final SyllabusBook book in syllabus.imported) {
    final bool isAtlas = book.id.startsWith('word_atlas');
    final String badge = isAtlas
        ? '插画词书'
        : (book.title.trim().isNotEmpty ? book.title.trim() : book.examTag);
    for (final SyllabusWord entry in book.words) {
      if (!(isAtlas || entry.hasIllustration)) continue;
      final String lemma = normalizeWord(entry.word);
      if (lemma.isEmpty || entry.imageUrl.trim().isEmpty) continue;
      if (isAtlas || !atlasByLemma.containsKey(lemma)) {
        atlasByLemma[lemma] = entry;
        atlasBadgeByLemma[lemma] = badge;
      }
    }
  }
  final List<ReviewSource> wordSources = <ReviewSource>[
    for (final WordEntry word in words)
      for (final WordPracticeMode mode in modes)
        _wordReviewSource(
          word,
          mode,
          bookLabel: bookLabelByLemma[normalizeWord(word.word)],
          atlas: atlasByLemma[normalizeWord(word.word)],
          atlasBadge: atlasBadgeByLemma[normalizeWord(word.word)],
          completedEpisodeIds: completedEpisodeIds,
          completedReadingIds: completedReadingIds,
        ),
  ];
  final library = ref.watch(chunkLibraryProvider);
  final List<ReviewSource> phraseSources = phrases.map((PhraseEntry phrase) {
    final x = library.byCard[phrase.id]?.at(phrase.reviewCount).active;
    return ReviewSource(
      exampleEn: x?.english ?? '',
      exampleZh: x?.zh ?? '',
      key: 'phrase:${phrase.id}',
      kind: reviewKindForPhraseEntry(phrase),
      question: x != null
          ? '${x.blank}\n${x.zh}'
          : phrase.chinese.trim().isEmpty
          ? '听原句，尝试用英语复述'
          : phrase.chinese.replaceFirst(RegExp(r' \(生词: .*\)$'), ''),
      answer: phrase.english,
      english: phrase.english,
      chinese: phrase.chinese,
      sourceLabel: '${phrase.course} · ${phrase.episode}',
      episodeId: phrase.episodeId,
      time: phrase.time,
      origin: 'favorite',
      legacyLastReview: DateTime.tryParse(phrase.lastReviewedAt ?? ''),
      legacyDue: _legacyDue(phrase, ref.read(reviewClockProvider)()),
      legacyReviewCount: phrase.reviewCount,
    );
  }).toList();
  // Book-only lemmas (not already covered by favorites / 斩掉归档).
  final List<ReviewSource> syllabusSources = <ReviewSource>[
    for (final SyllabusBook book in syllabusBooksForReview)
      for (final SyllabusWord entry in book.words)
        if (includeBookCard(book, entry))
          ReviewSource(
            key: syllabusReviewKey(book.id, entry.word),
            kind: book.isPatternBook ? ReviewKind.sentence : ReviewKind.word,
            question: entry.word,
            answer: entry.gloss,
            english: book.isPatternBook || book.isFoundationBook
                ? entry.word
                : (entry.example.isNotEmpty ? entry.example : ''),
            chinese: book.isPatternBook || book.isFoundationBook
                ? entry.gloss
                : (entry.exampleZh.isNotEmpty ? entry.exampleZh : ''),
            sourceLabel: isSceneMemoryBookId(book.id)
                ? '情景记忆 · ${entry.word}'
                : '词书 · ${book.title} · ${book.examTag}',
            origin: isSceneMemoryBookId(book.id) ? 'scene_memory' : 'syllabus',
            imageUrl: () {
              final String own = entry.imageUrl.trim();
              if (own.isNotEmpty) return own;
              return atlasByLemma[normalizeWord(entry.word)]?.imageUrl.trim() ??
                  '';
            }(),
            exampleEn: entry.example.isNotEmpty
                ? entry.example
                : (atlasByLemma[normalizeWord(entry.word)]?.example ?? ''),
            exampleZh: entry.exampleZh.isNotEmpty
                ? entry.exampleZh
                : (atlasByLemma[normalizeWord(entry.word)]?.exampleZh ?? ''),
            audioUrl: entry.preferredAudioUrl.isNotEmpty
                ? entry.preferredAudioUrl
                : (atlasByLemma[normalizeWord(entry.word)]?.preferredAudioUrl ??
                    ''),
            levelLabel: entry.cefr.trim().isNotEmpty
                ? entry.cefr.trim()
                : (atlasByLemma[normalizeWord(entry.word)]?.cefr.trim() ?? ''),
            bookBadgeTitle: book.id.startsWith('word_atlas') ||
                    (entry.imageUrl.trim().isNotEmpty ||
                        atlasByLemma.containsKey(normalizeWord(entry.word)))
                ? (book.id.startsWith('word_atlas')
                    ? '插画词书'
                    : (atlasBadgeByLemma[normalizeWord(entry.word)] ??
                        (book.title.trim().isNotEmpty
                            ? book.title.trim()
                            : book.examTag)))
                : (book.title.trim().isNotEmpty
                    ? book.title.trim()
                    : book.examTag),
          ),
  ];

  final mastered = <String>{
    for (final item in ref.watch(examErrorBookProvider))
      if (item.mastered) 'examerr:${item.id}',
  };
  final List<ReviewSource> memorySources = ref
      .watch(memoryItemStoreProvider)
      .where((item) => !mastered.contains(item.key))
      .map((MemoryItem item) => item.toSource())
      .toList(growable: false);

  // Favorites first (word cards + phrase/sentence book), then book-only / memory.
  return List<ReviewSource>.unmodifiable(<ReviewSource>[
    ...wordSources,
    ...phraseSources,
    ...syllabusSources,
    ...memorySources,
    for (final PlacementRow row
        in (ref.watch(
                      vocabularyPlacementProvider.select(
                        (PlacementRow profile) => profile['words'],
                      ),
                    )
                    as List<dynamic>? ??
                const <dynamic>[])
            .cast<PlacementRow>())
      if (!coveredLemmas.contains(
        normalizeWord('${row['word'] ?? ''}'),
      ))
        ReviewSource(
          key: 'recommended:${row['word']}',
          kind: ReviewKind.word,
          question: row['word'] as String,
          answer: row['definition_cn'] as String,
          english: '',
          chinese: '',
          sourceLabel: '公共词库 · 词频第 ${row['rank']} 位',
          origin: 'recommended',
        ),
  ]);
});

ReviewSourceLink _linkFromOccurrence(WordOccurrence item) {
  // Same episode/video: always bind the first (earliest) timeline hit.
  final WordContext? ctx = item.earliestContext;
  final List<String> parts = (ctx?.lineKey ?? '').split('-');
  final String mediaKind = item.mediaKind;
  return ReviewSourceLink(
    label: '${item.course} · ${item.episode}',
    episodeId: item.episodeId,
    time: ctx?.time ?? item.time,
    startMs: parts.isNotEmpty ? int.tryParse(parts.first) : null,
    endMs: parts.length > 1 ? int.tryParse(parts[1]) : null,
    english: ctx?.sentence ?? item.sentence,
    chinese: ctx?.chinese ?? item.chinese,
    mediaKind: mediaKind,
  );
}

List<ReviewSourceLink> _distinctOccurrenceLinks(WordEntry word) {
  final Set<String> seen = <String>{};
  final List<ReviewSourceLink> links = <ReviewSourceLink>[];
  for (final WordOccurrence item in word.occurrences) {
    final String dedupeKey = item.episodeId.trim().isNotEmpty
        ? item.episodeId.trim()
        : '${item.course.trim()}|${item.episode.trim()}';
    if (!seen.add(dedupeKey)) continue;
    links.add(_linkFromOccurrence(item));
  }
  return links;
}

int _wordEngagementScore(
  WordEntry word, {
  required Set<String> completedEpisodeIds,
  required Set<String> completedReadingIds,
}) {
  int score = word.occurrenceCount * 10 + word.repetitions * 5;
  if (word.favorite) score += 1000;
  bool fromFinished = false;
  for (final WordOccurrence o in word.occurrences) {
    final String ep = o.episodeId.trim();
    if (ep.isNotEmpty && completedEpisodeIds.contains(ep)) {
      fromFinished = true;
      score += 40;
    }
  }
  // Reading favorites tied to finished docs (doc id may appear as course/episode).
  if (word.favorite) {
    for (final WordOccurrence o in word.occurrences) {
      if (completedReadingIds.contains(o.episodeId.trim()) ||
          completedReadingIds.contains(o.course.trim())) {
        fromFinished = true;
        score += 40;
      }
    }
  }
  // Finished + favorited → strongest FSRS priority.
  if (word.favorite && fromFinished) score += 2000;
  return score;
}

ReviewSource _wordReviewSource(
  WordEntry word,
  WordPracticeMode mode, {
  String? bookLabel,
  SyllabusWord? atlas,
  String? atlasBadge,
  Set<String> completedEpisodeIds = const <String>{},
  Set<String> completedReadingIds = const <String>{},
}) {
  final WordOccurrence? occurrence = word.occurrences.firstOrNull;
  final WordContext? context = occurrence?.earliestContext;
  final String lineKey = context?.lineKey ?? '';
  final List<String> ms = lineKey.split('-');
  final int? startMs = ms.isNotEmpty ? int.tryParse(ms.first) : null;
  final int? endMs = ms.length > 1 ? int.tryParse(ms[1]) : null;
  final List<ReviewSourceLink> related = <ReviewSourceLink>[
    ..._distinctOccurrenceLinks(word),
    if (bookLabel != null && bookLabel.trim().isNotEmpty)
      ReviewSourceLink(label: bookLabel, mediaKind: '书籍'),
  ];
  final String mediaKind = occurrence?.mediaKind ?? '';
  final String rawLabel = occurrence == null
      ? (bookLabel == null || bookLabel.isEmpty ? '收藏生词' : bookLabel)
      : '${occurrence.course} · ${occurrence.episode}';
  final int engagement = _wordEngagementScore(
    word,
    completedEpisodeIds: completedEpisodeIds,
    completedReadingIds: completedReadingIds,
  );
  final String atlasImage = atlas?.imageUrl.trim() ?? '';
  final String atlasCefr = atlas?.cefr.trim() ?? '';
  return ReviewSource(
    key: vocabFsrsKey(word.word, mode),
    kind: switch (word.kind) {
      VocabCardKind.word => ReviewKind.word,
      VocabCardKind.phrase => ReviewKind.phrase,
      VocabCardKind.pattern => ReviewKind.sentence,
    },
    question: word.word,
    answer: word.primaryGloss.isNotEmpty
        ? word.primaryGloss
        : ((word.definitionCn?.trim().isNotEmpty ?? false)
              ? word.definitionCn!
              : word.offlineDefinitionCn ?? ''),
    english: context?.sentence ?? occurrence?.sentence ?? '',
    chinese:
        context?.apiTranslationCn ??
        context?.chinese ??
        occurrence?.chinese ??
        '',
    sourceLabel: mediaKind.isEmpty || rawLabel == '收藏生词' || rawLabel == bookLabel
        ? (bookLabel != null && occurrence == null
              ? '收藏 · $rawLabel'
              : rawLabel)
        : '$mediaKind · $rawLabel',
    cardType: mode.name,
    relatedSources: related,
    episodeId: occurrence?.episodeId,
    time: context?.time ?? occurrence?.time,
    startMs: startMs,
    endMs: endMs,
    origin: word.favorite ? 'favorite' : 'studied',
    engagementScore: engagement,
    imageUrl: atlasImage,
    exampleEn: atlas?.example ?? '',
    exampleZh: atlas?.exampleZh ?? '',
    audioUrl: atlas?.preferredAudioUrl ?? '',
    levelLabel: atlasCefr,
    bookBadgeTitle: atlasImage.isNotEmpty
        ? (atlasBadge?.trim().isNotEmpty == true ? atlasBadge!.trim() : '插画词书')
        : '',
  );
}

// An explicit old review flag may bring a future date forward, but must never
// discard an already overdue timestamp and its place in the queue.
DateTime? _legacyDue(PhraseEntry phrase, DateTime now) {
  final DateTime? due = DateTime.tryParse(phrase.nextReviewAt ?? '');
  if (phrase.needsReview && (due == null || due.isAfter(now))) return now;
  return due;
}

/// Video-linked lines stay as 句子; otherwise classify by English length
/// so oral idiomatic full sentences enter 句子复习, not 短语.
ReviewKind reviewKindForPhraseEntry(PhraseEntry phrase) {
  if (phrase.episodeId != null || phrase.courseId != null) {
    return ReviewKind.sentence;
  }
  return switch (vocabCardKindForLexeme(phrase.english)) {
    VocabCardKind.pattern => ReviewKind.sentence,
    VocabCardKind.phrase || VocabCardKind.word => ReviewKind.phrase,
  };
}

final NotifierProvider<DailyReviewNotifier, DailyReviewState>
dailyReviewProvider = NotifierProvider<DailyReviewNotifier, DailyReviewState>(
  DailyReviewNotifier.new,
);

class DailyReviewNotifier extends Notifier<DailyReviewState> {
  Future<void> _pending = Future<void>.value();
  int _generation = 0;
  bool _disposed = false;
  bool _syncing = false;
  Timer? _backupTimer;

  @override
  DailyReviewState build() {
    _disposed = false;
    final int generation = ++_generation;
    ref.onDispose(() {
      if (generation == _generation) {
        _disposed = true;
        _backupTimer?.cancel();
      }
    });
    final ReviewRepository repository = ref.watch(reviewRepositoryProvider);
    final List<ReviewSource> sources = ref.read(reviewSourcesProvider);
    final DailyReviewState loaded;
    final DailyReviewState initial;
    try {
      loaded = repository.load();
      initial = loaded.synchronize(
        sources,
        ref.read(reviewClockProvider)(),
      );
    } catch (_) {
      return const DailyReviewState(
        storageError: '复习记录暂时无法读取，原数据已保留。请重启应用后重试。',
      );
    }
    ref.listen(reviewSourcesProvider, (
      List<ReviewSource>? previous,
      List<ReviewSource> next,
    ) {
      unawaited(
        _catchUpSources(next).catchError((Object error) {
          /* The next explicit action retries; no saved records are replaced. */
        }),
      );
    });
    final newLimit = wordReviewSettingsProvider.select(
      (settings) => settings.dailyNewLimit,
    );
    void syncQuota() {
      unawaited(Future<void>.microtask(() async {
        if (_disposed || generation != _generation) return;
        try {
          await syncNewLimitFromWordSettings(ref.read(newLimit));
        } catch (_) {
          // Keep the existing review records if quota persistence fails.
        }
      }));
    }
    ref.listen<int>(newLimit, (_, __) => syncQuota());
    syncQuota();
    final bool legacyKeys = loaded.records.keys.any(
      (String key) => key.startsWith('word:'),
    );
    if (legacyKeys ||
        initial.nextOrder != loaded.nextOrder ||
        initial.records.length != loaded.records.length) {
      _pending = repository.save(initial);
      // Errors are reported by explicit actions instead of escaping as unhandled futures.
      unawaited(_pending.catchError((Object error) {}));
    }
    return initial;
  }

  /// Large books (favorites × modes) must not freeze the frame that revealed
  /// home. Small plans stay on the synchronous transaction tests already cover.
  Future<void> _catchUpSources(List<ReviewSource> sources) async {
    await Future<void>.delayed(Duration.zero);
    if (_disposed) return;
    final DateTime now = ref.read(reviewClockProvider)();
    if (sources.length <= 500) {
      await _transaction(
        (DailyReviewState current) => current.synchronize(sources, now),
      );
      return;
    }
    DailyReviewState current = state;
    const int step = 400;
    for (int i = 0; i < sources.length; i += step) {
      final int end = i + step < sources.length ? i + step : sources.length;
      current = current.synchronize(sources.sublist(i, end), now);
      await Future<void>.delayed(Duration.zero);
      if (_disposed) return;
    }
    if (current.nextOrder == state.nextOrder &&
        current.records.length == state.records.length) {
      return;
    }
    state = current;
    _pending = ref.read(reviewRepositoryProvider).save(current);
    await _pending;
  }

  Future<void> _transaction(
    DailyReviewState Function(DailyReviewState) update,
  ) {
    final int generation = _generation;
    final ReviewRepository repository = ref.read(reviewRepositoryProvider);
    final Future<void> operation = _pending.catchError((Object error) {}).then((
      _,
    ) async {
      if (_disposed || generation != _generation) return;
      if (state.storageError != null) throw StateError(state.storageError!);
      final DailyReviewState next = update(
        state.synchronize(
          ref.read(reviewSourcesProvider),
          ref.read(reviewClockProvider)(),
        ),
      );
      await repository.save(next);
      if (!_disposed && generation == _generation) state = next;
    });
    _pending = operation;
    return operation;
  }

  void scheduleCloudBackup({
    Duration delay = const Duration(seconds: 8),
  }) {
    if (!ref.read(authSessionProvider).isLoggedIn) return;
    _backupTimer?.cancel();
    _backupTimer = Timer(delay, () {
      if (_disposed) return;
      if (_syncing) {
        scheduleCloudBackup();
        return;
      }
      unawaited(syncCloudBackup());
    });
  }

  Future<String> syncCloudBackup() async {
    final AuthSessionState session = ref.read(authSessionProvider);
    final ReviewRepository repository = ref.read(reviewRepositoryProvider);
    if (!session.isLoggedIn || repository.account.isEmpty) {
      return '请先登录后再同步复习进度。';
    }
    if (_syncing) return '复习进度正在同步。';
    _syncing = true;
    final int generation = _generation;
    bool currentSession() =>
        !_disposed &&
        generation == _generation &&
        ref.read(authSessionProvider).accessToken == session.accessToken;
    try {
      await _pending;
      if (!currentSession()) return '账号已切换，请重新同步。';
      if (state.storageError != null) return state.storageError!;
      final Box<String> prefs = Hive.box<String>('prefs');
      final String checkpointKey = studyStorageKey(
        '${ReviewRepository.storageKey}:backup',
        repository.account,
      );
      final String checkpoint = prefs.get(checkpointKey) ?? '';
      final Map<String, dynamic>? saved = checkpoint.startsWith('{')
          ? jsonDecode(checkpoint) as Map<String, dynamic>
          : null;
      final List<String> legacy = checkpoint.split(':');
      final int? lastRevision =
          saved?['revision'] as int? ?? int.tryParse(legacy.first);
      final String lastDigest = saved?['digest'] as String? ?? legacy.last;
      Future<void> saveCheckpoint(
        int revision,
        String digest,
        DailyReviewState baseline,
      ) => prefs.put(
        checkpointKey,
        jsonEncode(<String, dynamic>{
          'revision': revision,
          'digest': digest,
          'baseline': baseline.toJson(),
        }),
      );
      final String localDigest = _reviewDigest(state);
      final Map<String, dynamic> localState = state.toJson();
      final AcquireApiClient api = ref.read(acquireApiClientProvider);
      final cloud = await api.reviewBackup(session.accessToken);
      if (!currentSession()) return '账号已切换，请重新同步。';
      final DailyReviewState? remote = cloud.state == null
          ? null
          : DailyReviewState.fromJson(cloud.state!);
      if (remote != null && _reviewDigest(remote) == localDigest) {
        await saveCheckpoint(cloud.revision, localDigest, remote);
        return '本机与云端复习进度一致。';
      }
      final bool localUnchanged = lastDigest == localDigest;
      // Quota alone is not progress — WordReviewSettings may sync a non-default
      // dailyNewLimit onto a blank device before cloud restore runs.
      final bool localHasProgress =
          state.days.isNotEmpty ||
          state.records.values.any((ReviewRecord record) => record.reviews > 0);
      if (remote != null && (localUnchanged || !localHasProgress)) {
        await _transaction((DailyReviewState current) {
          if (!currentSession() || _reviewDigest(current) != localDigest) {
            throw StateError('复习进度已变化，请重新同步。');
          }
          return remote.synchronize(
            ref.read(reviewSourcesProvider),
            ref.read(reviewClockProvider)(),
          );
        });
        if (!currentSession()) return '账号已切换，请重新同步。';
        await saveCheckpoint(cloud.revision, _reviewDigest(state), remote);
        return '已恢复云端复习进度。';
      }
      if (cloud.revision != 0 && cloud.revision != lastRevision) {
        final Object? baselineJson = saved?['baseline'];
        if (remote != null && baselineJson is Map<String, dynamic>) {
          final DailyReviewState? merged = _mergeReviewBackup(
            DailyReviewState.fromJson(baselineJson),
            DailyReviewState.fromJson(localState),
            remote,
          );
          if (merged != null) {
            await _transaction((DailyReviewState current) {
              if (!currentSession() || _reviewDigest(current) != localDigest) {
                throw StateError('复习进度已变化，请重新同步。');
              }
              return merged;
            });
            if (!currentSession()) return '账号已切换，请重新同步。';
            final String digest = _reviewDigest(merged);
            // The cloud revision is still the remote snapshot. Persist it as
            // the common ancestor before attempting the conditional upload.
            await saveCheckpoint(cloud.revision, lastDigest, remote);
            final uploaded = await api.reviewBackup(
              session.accessToken,
              revision: cloud.revision,
              state: merged.toJson(),
            );
            if (!currentSession()) return '账号已切换，请重新同步。';
            await saveCheckpoint(uploaded.revision, digest, merged);
            return '已合并本机和云端的复习进度。';
          }
        }
        return '本机和云端都有复习记录，已保留两份进度，等待合并。';
      }
      final uploaded = await api.reviewBackup(
        session.accessToken,
        revision: cloud.revision,
        state: localState,
      );
      if (!currentSession()) return '账号已切换，请重新同步。';
      await saveCheckpoint(
        uploaded.revision,
        localDigest,
        DailyReviewState.fromJson(localState),
      );
      return '已备份复习次数和下次复习时间。';
    } on DioException catch (error) {
      final int? status = error.response?.statusCode;
      if (currentSession() &&
          (status == null || status == 409 || status >= 500)) {
        scheduleCloudBackup(delay: const Duration(minutes: 1));
      }
      return status == 409 ? '云端复习记录刚更新，请重新同步。' : '暂时无法同步复习进度，本机记录已保留。';
    } on StateError catch (error) {
      return error.message;
    } catch (_) {
      return '暂时无法同步复习进度，本机记录已保留。';
    } finally {
      _syncing = false;
    }
  }

  String _reviewDigest(DailyReviewState value) =>
      sha256.convert(utf8.encode(jsonEncode(value.toJson()))).toString();

  Future<void> setDailyNewLimit(int limit) async {
    final int generation = _generation;
    final int next = limit.clamp(0, 150);
    // Keep WordReviewSettings as the shared quota source so rebuild/syncQuota
    // does not overwrite an explicit review-limit change with the settings default.
    final WordReviewSettings wordSettings = ref.read(wordReviewSettingsProvider);
    if (wordSettings.dailyNewLimit != next) {
      await ref
          .read(wordReviewSettingsProvider.notifier)
          .setDailyNewLimit(next);
    }
    if (_disposed || generation != _generation) return;
    await _transaction((DailyReviewState current) => current.withLimit(next));
    if (!_disposed && generation == _generation) scheduleCloudBackup();
  }

  /// Upsert a catalog memory item and enroll / bump its FSRS card.
  Future<String> ingestMemoryItem(
    MemoryItem item, {
    Duration? dueAfter,
    bool markLearned = false,
    fsrs.Rating? softGrade,
  }) async {
    await ref.read(memoryItemStoreProvider.notifier).upsert(item);
    final DateTime now = ref.read(reviewClockProvider)();
    await _transaction((DailyReviewState current) {
      DailyReviewState next = current.synchronize(
        ref.read(reviewSourcesProvider),
        now,
      );
      final ReviewRecord? previous = next.records[item.key];
      if (previous == null) return next;
      final fsrs.Card card = fsrs.Card.fromMap(previous.card.toMap());
      if (dueAfter != null) {
        card.due = now.toUtc().add(dueAfter);
      } else if (softGrade == fsrs.Rating.again ||
          softGrade == fsrs.Rating.hard) {
        // Pull forward so it appears in today's queue.
        if (card.due.isAfter(now)) card.due = now.toUtc();
      }
      DateTime? first = previous.firstLearnedAt;
      int reviews = previous.reviews;
      int? lastRating = previous.lastRating;
      if (markLearned && first == null) {
        first = now.toUtc();
        reviews = reviews == 0 ? 1 : reviews;
        lastRating = lastRating ?? (softGrade ?? fsrs.Rating.good).index;
      }
      if (softGrade != null && !previous.isNew) {
        final fsrs.Card scheduled = previous.scheduledCard(softGrade, now);
        if (dueAfter != null) scheduled.due = now.toUtc().add(dueAfter);
        // Apply a quiet grade without consuming daily new quota.
        final ReviewRecord graded = ReviewRecord(
          key: previous.key,
          order: previous.order,
          addedAt: previous.addedAt,
          card: scheduled,
          firstLearnedAt: first ?? now.toUtc(),
          reviews: previous.reviews + 1,
          lapses: previous.lapses +
              (softGrade == fsrs.Rating.again ? 1 : 0),
          lastRating: softGrade.index,
        );
        return DailyReviewState(
          records: Map<String, ReviewRecord>.unmodifiable(
            <String, ReviewRecord>{...next.records, item.key: graded},
          ),
          days: next.days,
          dailyNewLimit: next.dailyNewLimit,
          nextOrder: next.nextOrder,
          dueReviewsSinceNew: next.dueReviewsSinceNew,
          storageError: next.storageError,
        );
      }
      final ReviewRecord updated = ReviewRecord(
        key: previous.key,
        order: previous.order,
        addedAt: previous.addedAt,
        card: card,
        firstLearnedAt: first,
        reviews: reviews,
        lapses: previous.lapses,
        lastRating: lastRating,
      );
      return DailyReviewState(
        records: Map<String, ReviewRecord>.unmodifiable(
          <String, ReviewRecord>{...next.records, item.key: updated},
        ),
        days: next.days,
        dailyNewLimit: next.dailyNewLimit,
        nextOrder: next.nextOrder,
        dueReviewsSinceNew: next.dueReviewsSinceNew,
        storageError: next.storageError,
      );
    });
    if (softGrade == fsrs.Rating.again || softGrade == fsrs.Rating.hard) {
      final MissedReviewBook missed = MissedReviewBook(
        account: ref.read(studyAccountProvider),
      );
      await missed.markMissed(item.key);
    }
    if (softGrade == fsrs.Rating.again) {
      final VocabularyPlacement placement = ref.read(
        vocabularyPlacementProvider.notifier,
      );
      await _extinguishMasteryAfterFail(
        key: item.key,
        source: null,
        placement: placement,
        account: placement.accountKey,
      );
    }
    scheduleCloudBackup();
    return item.key;
  }

  Future<String> ingestClip({
    required String episodeId,
    required String english,
    required String chinese,
    required int startMs,
    required int endMs,
    required String startTime,
    String? courseTitle,
    String? episodeTitle,
    String origin = 'manual',
    fsrs.Rating? softGrade,
  }) {
    final MemoryItem item = MemoryIngest.clipFromLine(
      episodeId: episodeId,
      english: english,
      chinese: chinese,
      startMs: startMs,
      endMs: endMs,
      startTime: startTime,
      courseTitle: courseTitle,
      episodeTitle: episodeTitle,
      origin: origin,
    );
    return ingestMemoryItem(item, softGrade: softGrade);
  }

  Future<String> ingestCafeSkill(
    int levelIndex, {
    required bool firstClear,
  }) {
    final MemoryItem item = MemoryIngest.cafeSkill(levelIndex);
    if (firstClear) {
      return ingestMemoryItem(
        item,
        dueAfter: const Duration(hours: 24),
        markLearned: true,
      );
    }
    return ingestMemoryItem(item, softGrade: fsrs.Rating.good);
  }

  Future<void> ingestShadowingFail({
    required String episodeId,
    required String english,
    required String chinese,
    required int startMs,
    required int endMs,
    required String startTime,
    required int scorePercent,
    String? courseTitle,
    String? episodeTitle,
  }) async {
    final fsrs.Rating? rating = MemoryIngest.ratingForShadowScore(scorePercent);
    if (rating == null) return;
    final MemoryItem item = MemoryIngest.clipFromLine(
      episodeId: episodeId,
      english: english,
      chinese: chinese,
      startMs: startMs,
      endMs: endMs,
      startTime: startTime,
      courseTitle: courseTitle,
      episodeTitle: episodeTitle,
      origin: 'shadowing',
    );
    await ingestMemoryItem(
      item,
      markLearned: true,
      softGrade: rating,
      dueAfter: Duration.zero,
    );
  }

  Future<void> reviewToday(String key) async {
    final int generation = _generation;
    await _transaction((DailyReviewState current) {
      if (!ref
          .read(reviewSourcesProvider)
          .any((ReviewSource s) => s.key == key)) {
        throw StateError('这条内容已不在收藏中。');
      }
      return current.reviewToday(key, ref.read(reviewClockProvider)());
    });
    if (_disposed || generation != _generation) return;
    scheduleCloudBackup();
    if (!key.startsWith('phrase:')) return;
    ref
        .read(phraseBookProvider.notifier)
        .updatePhrase(
          key.substring('phrase:'.length),
          (PhraseEntry phrase) => phrase.copyWith(
            needsReview: true,
            nextReviewAt: state.records[key]!.card.due.toIso8601String(),
          ),
        );
  }

  /// Mark demo keys as already-learned and due now (so「今日背词」有复习项).
  Future<void> seedDueKeys(List<String> keys) async {
    if (keys.isEmpty) return;
    final DateTime now = ref.read(reviewClockProvider)();
    await _transaction((DailyReviewState current) {
      DailyReviewState next = current.synchronize(
        ref.read(reviewSourcesProvider),
        now,
      );
      final Map<String, ReviewRecord> records =
          Map<String, ReviewRecord>.from(next.records);
      for (final String key in keys) {
        final ReviewRecord? previous = records[key];
        if (previous == null) continue;
        final fsrs.Card card = fsrs.Card.fromMap(previous.card.toMap());
        card.due = now
            .toUtc()
            .subtract(const Duration(hours: 1));
        records[key] = ReviewRecord(
          key: key,
          order: previous.order,
          addedAt: previous.addedAt,
          card: card,
          firstLearnedAt:
              previous.firstLearnedAt ??
              now.toUtc().subtract(const Duration(days: 2)),
          reviews: previous.reviews > 0 ? previous.reviews : 1,
          lapses: previous.lapses,
          lastRating: previous.lastRating ?? fsrs.Rating.good.index,
        );
      }
      return DailyReviewState(
        records: Map<String, ReviewRecord>.unmodifiable(records),
        days: next.days,
        dailyNewLimit: next.dailyNewLimit,
        nextOrder: next.nextOrder,
        dueReviewsSinceNew: next.dueReviewsSinceNew,
        storageError: next.storageError,
      );
    });
  }

  Future<void> removeKeys(Set<String> keys) async {
    if (keys.isEmpty) return;
    await _transaction((DailyReviewState current) {
      final Map<String, ReviewRecord> records =
          Map<String, ReviewRecord>.from(current.records)
            ..removeWhere((String key, _) => keys.contains(key));
      return DailyReviewState(
        records: Map<String, ReviewRecord>.unmodifiable(records),
        days: current.days,
        dailyNewLimit: current.dailyNewLimit,
        nextOrder: current.nextOrder,
        dueReviewsSinceNew: current.dueReviewsSinceNew,
        storageError: current.storageError,
      );
    });
  }

  /// Apply LingQ-style soft consolidations queued after 3 in-video encounters.
  /// Due cards get a Good grade; not-yet-due cards are pulled forward to today.
  Future<void> drainEncounterSoftCredits() async {
    final WordEncounterStore store = WordEncounterStore(
      account: ref.read(studyAccountProvider),
    );
    final List<String> keys = store.peekSoftCredits();
    if (keys.isEmpty) return;
    final DateTime now = ref.read(reviewClockProvider)();
    final List<String> applied = <String>[];
    for (final String key in keys) {
      final ReviewRecord? record = state.records[key];
      if (record == null || record.isNew) continue;
      try {
        if (record.card.due.isAfter(now)) {
          await _transaction(
            (DailyReviewState current) => current.reviewToday(key, now),
          );
        } else {
          await grade(
            key,
            fsrs.Rating.good,
            expectedReviews: record.reviews,
          );
        }
        applied.add(key);
      } catch (_) {
        // Card may have been removed or concurrently graded.
      }
    }
    if (applied.isNotEmpty) {
      await store.acknowledgeSoftCredits(applied);
    }
  }

  /// One-click import of community pack vocab into favorites + FSRS queue.
  Future<({int enrolled, int skipped})> importPackVocab(
    List<Map<String, dynamic>> vocab, {
    String packTitle = '',
  }) async {
    final WordBookNotifier book = ref.read(wordBookProvider.notifier);
    final String source = packTitle.trim().isEmpty ? '社区素材包' : packTitle.trim();
    int enrolled = 0;
    int skipped = 0;
    for (final Map<String, dynamic> row in vocab) {
      final String word = '${row['word'] ?? row['lemma'] ?? ''}'.trim();
      if (word.isEmpty) {
        skipped += 1;
        continue;
      }
      final String gloss =
          '${row['gloss'] ?? row['chinese'] ?? row['definition'] ?? ''}'.trim();
      final bool added = book.addFavoriteWord(
        rawWord: word,
        episodeId: 'community-pack',
        course: source,
        episode: '词表',
        time: '00:00',
        lineKey: 'pack-$word',
        sentence: gloss.isEmpty ? word : gloss,
        chinese: gloss,
        generatedDefinition: gloss.isEmpty ? null : gloss,
      );
      if (added) {
        await ref.read(memoryItemStoreProvider.notifier).upsert(MemoryItem(
          key: 'community-pack:${normalizeWord(word)}',
          kind: ReviewKind.word,
          question: word,
          answer: gloss,
          english: '',
          chinese: gloss,
          sourceLabel: source,
          origin: 'community',
        ));
        enrolled += 1;
      } else {
        skipped += 1;
      }
    }
    final DateTime now = ref.read(reviewClockProvider)();
    await _transaction((DailyReviewState current) {
      return current.synchronize(ref.read(reviewSourcesProvider), now);
    });
    scheduleCloudBackup();
    return (enrolled: enrolled, skipped: skipped);
  }

  /// After importing / activating a 词书: mark 熟词 learned + queue one-shot retest.
  Future<SyllabusImportOverlap> applySyllabusImportOverlap(
    SyllabusBook book,
  ) async {
    if (ref.read(syllabusBooksProvider).activeBookId != book.id) {
      throw StateError('请先选择这本词书。');
    }
    final DateTime now = ref.read(reviewClockProvider)();
    final List<WordEntry> words = ref.read(wordBookProvider);
    final PlacementRow profile = ref.read(vocabularyPlacementProvider);
    final Set<String> placementLearned = <String>{
      for (final dynamic item
          in profile['learnedWords'] as List<dynamic>? ?? const <dynamic>[])
        normalizeWord('$item'),
    }..remove('');
    // Ensure book cards exist in FSRS before seeding known retests.
    // Prefer an explicit book-aware source list so a briefly stale provider
    // cannot drop 1849 newly downloaded lemmas from today's waiting pool.
    final List<ReviewSource> sources = _sourcesWithSyllabusBook(book);
    await _transaction((DailyReviewState current) {
      return current.synchronize(sources, now);
    });
    final SyllabusImportOverlap overlap = computeSyllabusImportOverlap(
      book: book,
      words: words,
      records: state.records,
      now: now,
      placementLearned: placementLearned,
    );
    final SyllabusBooksNotifier books = ref.read(
      syllabusBooksProvider.notifier,
    );
    final Set<String> previouslyCompleted = <String>{
      for (final SyllabusWord item in book.words)
        if (state.records[syllabusReviewKey(book.id, item.word)]
            case final ReviewRecord record
            when !record.isNew && record.lastRating != fsrs.Rating.again.value)
          item.word,
    };
    for (final String lemma in <String>{
      ...overlap.knownLemmas,
      ...previouslyCompleted,
    }) {
      await books.recordLearned(book.id, lemma);
    }
    if (overlap.knownLemmas.isNotEmpty) {
      await _transaction((DailyReviewState current) {
        return seedKnownSyllabusRetests(
          state: current,
          book: book,
          knownLemmas: overlap.knownLemmas,
          now: now,
        );
      });
    }
    scheduleCloudBackup();
    return overlap;
  }

  /// Keep FSRS new-learn quota aligned with the words-plan setting.
  Future<void> syncNewLimitFromWordSettings(int wordPlanLimit) async {
    final int next = wordPlanLimit.clamp(0, 150);
    if (state.dailyNewLimit == next) return;
    await setDailyNewLimit(next);
  }

  /// [reviewSourcesProvider] plus every lemma from [book].
  List<ReviewSource> _sourcesWithSyllabusBook(SyllabusBook book) {
    final List<ReviewSource> base = ref.read(reviewSourcesProvider);
    final Set<String> keys = <String>{
      for (final ReviewSource source in base) source.key,
    };
    final List<ReviewSource> extra = <ReviewSource>[];
    for (final SyllabusWord entry in book.words) {
      final String lemma = normalizeWord(entry.word);
      if (lemma.isEmpty) continue;
      final String key = syllabusReviewKey(book.id, lemma);
      if (!keys.add(key)) continue;
      extra.add(
        ReviewSource(
          key: key,
          kind: book.isPatternBook ? ReviewKind.sentence : ReviewKind.word,
          question: entry.word,
          answer: entry.gloss,
          english: book.isPatternBook || book.isFoundationBook
              ? entry.word
              : '',
          chinese: book.isPatternBook || book.isFoundationBook
              ? entry.gloss
              : '',
          sourceLabel: '词书 · ${book.title} · ${book.examTag}',
          origin: 'syllabus',
        ),
      );
    }
    if (extra.isEmpty) return base;
    return List<ReviewSource>.unmodifiable(<ReviewSource>[...base, ...extra]);
  }

  Future<void> grade(
    String key,
    fsrs.Rating rating, {
    required int expectedReviews,
  }) async {
    final int generation = _generation;
    final VocabularyPlacement placement = ref.read(
      vocabularyPlacementProvider.notifier,
    );
    final String account = placement.accountKey;
    DateTime? previouslyLearnedAt;
    ReviewSource? gradedSource;
    await _transaction((DailyReviewState current) {
      gradedSource = ref
          .read(reviewSourcesProvider)
          .where((ReviewSource source) => source.key == key)
          .firstOrNull;
      if (gradedSource == null) throw StateError('这条内容已不在收藏中。');
      previouslyLearnedAt = current.records[key]?.firstLearnedAt;
      return current.grade(
        key,
        rating,
        ref.read(reviewClockProvider)(),
        expectedReviews: expectedReviews,
      );
    });
    if (_disposed || generation != _generation) return;
    scheduleCloudBackup();
    final MissedReviewBook missed = MissedReviewBook(
      account: ref.read(studyAccountProvider),
    );
    if (rating == fsrs.Rating.again || rating == fsrs.Rating.hard) {
      await missed.markMissed(key);
      if (rating == fsrs.Rating.again) {
        await _extinguishMasteryAfterFail(
          key: key,
          source: gradedSource,
          placement: placement,
          account: account,
        );
      }
    } else if (rating == fsrs.Rating.good || rating == fsrs.Rating.easy) {
      await missed.clearKey(key);
      unawaited(_earnReviewPoints(key: key, rating: rating));
      // Word Guard Forest: candy / pet shards from everyday review.
      unawaited(
        ref.read(wordGuardCollectiblesProvider.notifier).onReviewGood(),
      );
      unawaited(ref.read(seasonReporterProvider).reviewCard(key));
    }
    // Keep the words-page streak in sync with the authoritative FSRS path.
    await ref.read(wordBookProvider.notifier).bumpReviewStreak();
    if (!_disposed &&
        gradedSource?.kind == ReviewKind.word &&
        (rating == fsrs.Rating.good || rating == fsrs.Rating.easy)) {
      await placement.recordLearnedWord(
        gradedSource!.question,
        previouslyLearnedAt: previouslyLearnedAt,
        accountAtReview: account,
      );
    }
    if (!_disposed && generation == _generation && rating != fsrs.Rating.again) {
      final SyllabusBook? book = ref.read(syllabusBooksProvider).activeBook;
      final String? lemma = lemmaFromReviewKey(key);
      final SyllabusWord? studied = book?.words.where((SyllabusWord item) {
        return syllabusReviewKey(book.id, item.word) == key ||
            (key.startsWith('entry:') && normalizeWord(item.word) == lemma);
      }).firstOrNull;
      if (book != null && studied != null) {
        await ref.read(syllabusBooksProvider.notifier)
            .recordLearned(book.id, studied.word);
      }
    }
    if (_disposed || generation != _generation || !key.startsWith('phrase:')) {
      return;
    }
    final ReviewRecord record = state.records[key]!;
    // Keep the existing phrase-library due filter consistent with the one
    // authoritative FSRS schedule. Legacy review routes use the same screen.
    ref
        .read(phraseBookProvider.notifier)
        .updatePhrase(
          key.substring('phrase:'.length),
          (PhraseEntry phrase) => phrase.copyWith(
            lastReviewedAt: record.card.lastReview?.toIso8601String(),
            nextReviewAt: record.card.due.toIso8601String(),
            needsReview: rating == fsrs.Rating.again && !key.startsWith('phrase:phrase-chunk-v1-'),
            reviewCount: record.reviews,
            lapseCount: record.lapses,
            rating: rating == fsrs.Rating.again
                ? (phrase.rating > 0 ? phrase.rating - 1 : 0)
                : phrase.rating,
          ),
        );
  }

  /// Placement finished → bulk「点亮」likely-known lemmas on goal/active books.
  Future<int> applyPlacementMasteryLightup() async {
    final PlacementRow profile = ref.read(vocabularyPlacementProvider);
    final Set<String> lighted = <String>{
      for (final dynamic item
          in profile['learnedWords'] as List<dynamic>? ?? const <dynamic>[])
        normalizeWord('$item'),
    }..remove('');
    if (lighted.isEmpty) return 0;

    final WordBookNotifier words = ref.read(wordBookProvider.notifier);
    for (final String lemma in lighted) {
      await words.markKnownFromMastery(lemma);
    }

    final SyllabusBooksState books = ref.read(syllabusBooksProvider);
    final SyllabusBooksNotifier booksNotifier =
        ref.read(syllabusBooksProvider.notifier);
    final Set<String> bookIds = <String>{
      if (books.activeBookId.isNotEmpty) books.activeBookId,
      ref.read(vocabGoalProvider).syllabusBookId,
    };
    final DateTime now = ref.read(reviewClockProvider)();
    int marked = 0;
    for (final String bookId in bookIds) {
      final SyllabusBook? book = books.bookById(bookId);
      if (book == null) continue;
      final List<String> hits = <String>[
        for (final SyllabusWord w in book.words)
          if (lighted.contains(normalizeWord(w.word))) w.word,
      ];
      if (hits.isEmpty) continue;
      await _transaction((DailyReviewState current) {
        return current.synchronize(_sourcesWithSyllabusBook(book), now);
      });
      for (final String lemma in hits) {
        await booksNotifier.recordLearned(bookId, lemma);
        marked += 1;
      }
      await _transaction((DailyReviewState current) {
        return seedKnownSyllabusRetests(
          state: current,
          book: book,
          knownLemmas: hits,
          now: now,
        );
      });
    }
    scheduleCloudBackup();
    return marked;
  }

  Future<void> _extinguishMasteryAfterFail({
    required String key,
    required ReviewSource? source,
    required VocabularyPlacement placement,
    required String account,
  }) async {
    final String? lemma = lemmaFromReviewKey(key) ??
        (source?.kind == ReviewKind.word
            ? normalizeWord(source!.question)
            : null);
    if (lemma == null || lemma.isEmpty) return;

    await placement.extinguishLearnedWord(lemma, accountAtReview: account);
    await ref.read(wordBookProvider.notifier).extinguishMastery(lemma);
    await ref.read(vocabChunkMasteryProvider.notifier).extinguishLemma(lemma);

    final SyllabusBooksState books = ref.read(syllabusBooksProvider);
    final SyllabusBooksNotifier booksNotifier =
        ref.read(syllabusBooksProvider.notifier);
    for (final String bookId in <String>{
      if (books.activeBookId.isNotEmpty) books.activeBookId,
      ...books.learnedByBook.keys,
    }) {
      await booksNotifier.clearLearned(bookId, lemma);
    }
  }

  Future<void> _earnReviewPoints({
    required String key,
    required fsrs.Rating rating,
  }) async {
    if (!ref.read(authSessionProvider).isLoggedIn) return;
    final String reason =
        rating == fsrs.Rating.easy ? 'fsrs_easy' : 'fsrs_good';
    final String day = reviewDayKey(ref.read(reviewClockProvider)());
    final String digest = sha1.convert(utf8.encode('$reason:$key:$day')).toString();
    final AvatarMeNotifier avatar = ref.read(avatarMeProvider.notifier);
    await avatar.earn(
      reason: reason,
      clientEventId: 'fsrs:$digest',
    );
    await avatar.earn(
      reason: 'daily_review_checkin',
      clientEventId: 'daily_review_checkin:$day',
    );
  }
}

DailyReviewState? _mergeReviewBackup(
  DailyReviewState base,
  DailyReviewState local,
  DailyReviewState remote,
) {
  if (local.dailyNewLimit != base.dailyNewLimit &&
      remote.dailyNewLimit != base.dailyNewLimit &&
      local.dailyNewLimit != remote.dailyNewLimit) {
    return null;
  }
  final Map<String, ReviewRecord> records = <String, ReviewRecord>{};
  final Set<int> usedOrders = <int>{};
  int nextOrder = local.nextOrder > remote.nextOrder
      ? local.nextOrder
      : remote.nextOrder;
  for (final String key in <String>{
    ...base.records.keys,
    ...remote.records.keys,
    ...local.records.keys,
  }) {
    final ReviewRecord? before = base.records[key];
    final ReviewRecord? here = local.records[key];
    final ReviewRecord? there = remote.records[key];
    final String baseline = jsonEncode(before?.toJson());
    final bool localChanged = jsonEncode(here?.toJson()) != baseline;
    final bool remoteChanged = jsonEncode(there?.toJson()) != baseline;
    if (localChanged && remoteChanged) return null;
    ReviewRecord? selected = localChanged ? here : there;
    if (selected == null) continue;
    if (!usedOrders.add(selected.order)) {
      final Map<String, dynamic> json = selected.toJson();
      json['order'] = nextOrder;
      (json['card'] as Map<String, dynamic>)['cardId'] = nextOrder;
      selected = ReviewRecord.fromJson(json);
      usedOrders.add(nextOrder++);
    }
    records[key] = selected;
  }
  final Map<String, ReviewDay> days = <String, ReviewDay>{};
  for (final String key in <String>{
    ...base.days.keys,
    ...remote.days.keys,
    ...local.days.keys,
  }) {
    final ReviewDay before = base.days[key] ?? const ReviewDay();
    final ReviewDay here = local.days[key] ?? const ReviewDay();
    final ReviewDay there = remote.days[key] ?? const ReviewDay();
    final int reviews = here.reviews + there.reviews - before.reviews;
    final int learned = here.newLearned + there.newLearned - before.newLearned;
    if (reviews < 0 || learned < 0) return null;
    days[key] = ReviewDay(reviews: reviews, newLearned: learned);
  }
  return DailyReviewState(
    records: records,
    days: days,
    dailyNewLimit: local.dailyNewLimit == base.dailyNewLimit
        ? remote.dailyNewLimit
        : local.dailyNewLimit,
    nextOrder: nextOrder,
    dueReviewsSinceNew: local.dueReviewsSinceNew,
  );
}


/// Atlas / illustrated-book lookup that also tries inflection + hyphen variants
/// so every book shares the same lemma→art enrichment as [resolveAtlasImageUrl].
class _AtlasVariantMap<V> {
  final Map<String, V> _exact = <String, V>{};

  V? operator [](String lemma) {
    final V? direct = _exact[lemma];
    if (direct != null) return direct;
    for (final String variant in atlasLemmaVariants(lemma)) {
      final V? hit = _exact[normalizeWord(variant)];
      if (hit != null) return hit;
    }
    return null;
  }

  void operator []=(String lemma, V value) => _exact[lemma] = value;

  bool containsKey(String lemma) => this[lemma] != null;
}