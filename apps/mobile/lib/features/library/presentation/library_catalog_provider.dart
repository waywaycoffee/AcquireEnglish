import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/presentation/perf/frame_jank_meter.dart';
import 'package:hive_ce/hive.dart';
import 'package:path_provider/path_provider.dart';

import '../../authentication/presentation/auth_session.dart';
import '../../daily_path/data/oral_core_library_mapper.dart';
import '../../daily_path/domain/oral_core_series.dart';
import '../../daily_path/domain/course_plan.dart';
import '../../daily_path/presentation/course_plan_provider.dart';
import '../../words/presentation/word_book_provider.dart';
import '../../learning_modules/american_ipa_course.dart';
import '../../learning_modules/british_ipa_course.dart';
import '../../learning_modules/phonics_nessy_course.dart';
import '../../drama/data/drama_cover_cache.dart';
import '../../drama/domain/drama_course.dart';
import '../../import_course/data/bilibili_cover_refresh.dart';
import '../../import_course/data/bilibili_episode_prepare.dart';
import '../../import_course/data/bilibili_multipage.dart';
import '../../import_course/domain/bilibili_import.dart';
import '../../import_course/domain/import_match.dart';
import '../../membership/domain/free_trial_seeds.dart';
import '../../player/presentation/asr_subtitle_cache.dart';
import '../../player/presentation/subtitle_file_persist.dart';
import '../../subtitle_completion/shared_bilibili_subtitle_sync.dart';
import '../../sync/data/acquire_api_client.dart';
import '../data/authorized_cover_paths.dart';
import '../data/course_pack_mapper.dart';
import 'course_directory_relink.dart';
import 'library_mock_data.dart';

const String _libraryCatalogStorageKey = 'imported_library_courses_v1';

/// Hive blobs above this stay off the UI isolate's first frame.
const int _kSyncCatalogJsonChars = 48 * 1024;

Object? decodeLibraryCatalogJson(String raw) => jsonDecode(raw);

/// 片库"结构签名"：只反映有哪些课/集、标题多长，不含进度与时长。
/// 播放进度 tick 会让列表整体换新，但签名不变，列表页可据此跳过重算。
int catalogStructureSignature(List<LibraryCourseData> courses) {
  int hash = 17;
  hash = hash * 31 + courses.length;
  for (final LibraryCourseData course in courses) {
    hash = (hash * 31 + course.id.hashCode + course.title.length) & 0x3fffffff;
    hash = (hash * 31 + course.episodes.length) & 0x3fffffff;
  }
  return hash;
}

final NotifierProvider<LibraryCatalogNotifier, List<LibraryCourseData>>
libraryCatalogProvider =
    NotifierProvider<LibraryCatalogNotifier, List<LibraryCourseData>>(
      LibraryCatalogNotifier.new,
    );

final Provider<List<LibraryCourseData>> recentLearningCoursesProvider =
    Provider<List<LibraryCourseData>>((Ref ref) {
      final List<MapEntry<int, LibraryCourseData>> courses =
          ref.watch(libraryCatalogProvider).asMap().entries.toList()..sort((
            MapEntry<int, LibraryCourseData> a,
            MapEntry<int, LibraryCourseData> b,
          ) {
            final int byTime = (b.value.lastStudiedAtMs ?? 0).compareTo(
              a.value.lastStudiedAtMs ?? 0,
            );
            return byTime == 0 ? a.key.compareTo(b.key) : byTime;
          });
      return courses
          .map((MapEntry<int, LibraryCourseData> item) => item.value)
          .toList(growable: false);
    });

class LibraryCatalogNotifier extends Notifier<List<LibraryCourseData>> {
  String? _lastStudiedCourseId;
  String? _progressGateEpisodeId;
  int _progressGatePercent = -1;
  int _progressGateAtMs = 0;
  Future<void>? _hydrateDone;

  Future<void> _waitUntilCatalogHydrated() async {
    final Future<void>? pending = _hydrateDone;
    if (pending != null) await pending;
  }

  @override
  List<LibraryCourseData> build() {
    final Stopwatch _sw = Stopwatch()..start();
    final List<LibraryCourseData> _out = _buildInner();
    FrameJankMeter.span('catalog.build', _sw.elapsedMicroseconds);
    return _out;
  }

  List<LibraryCourseData> _buildInner() {
    const List<LibraryCourseData> baseCatalog = libraryCourses;

    if (!Hive.isBoxOpen('prefs')) {
      return baseCatalog;
    }

    final String? stored = Hive.box<String>(
      'prefs',
    ).get(_libraryCatalogStorageKey);
    if (stored == null || stored.isEmpty) {
      return baseCatalog;
    }

    if (stored.length <= _kSyncCatalogJsonChars) {
      return _assembleCatalog(_healSaved(_decodeCourses(stored)));
    }

    final Completer<void> done = Completer<void>();
    _hydrateDone = done.future;
    unawaited(_hydrateLargeCatalog(stored, done));
    return baseCatalog;
  }

  List<LibraryCourseData> _healSaved(List<LibraryCourseData> decoded) {
    return pruneSubsumedDramaFlats(
      decoded
          .map(_healInternalIdTitles)
          .map(_healDramaPlaceholderCover)
          .map(_healAuthorizedCover)
          .toList(growable: false),
    );
  }

  /// 旧数据里授权课程封面存的是 i.ytimg.com，大陆网络必然白块；按课程 id
  /// 还原频道与 YouTube id，改成服务端抽帧封面。
  LibraryCourseData _healAuthorizedCover(LibraryCourseData course) {
    final String id = course.id;
    if (!id.startsWith('authorized-')) return course;
    final bool legacy = isLegacyYoutubeCover(course.coverImage);
    if (!legacy && course.coverImage.trim().isNotEmpty) return course;
    final String rest = id.substring('authorized-'.length);
    final int dash = rest.indexOf('-');
    if (dash <= 0) return course;
    final String channel = rest.substring(0, dash);
    final String youtubeId = rest.substring(dash + 1);
    final String cover = authorizedFrameCoverPath(
      channel: channel,
      youtubeId: youtubeId,
    );
    if (cover.isEmpty) return course;
    final List<LibraryEpisodeItem> episodes = course.episodes
        .map(
          (LibraryEpisodeItem e) => isLegacyYoutubeCover(e.coverImage) || e.coverImage.trim().isEmpty
              ? e.copyWith(coverImage: cover)
              : e,
        )
        .toList(growable: false);
    return course.copyWith(coverImage: cover, episodes: episodes);
  }

  List<LibraryCourseData> _assembleCatalog(List<LibraryCourseData> saved) {
    const List<LibraryCourseData> baseCatalog = libraryCourses;
    return <LibraryCourseData>[
      for (final LibraryCourseData course in baseCatalog)
        _withBuiltInDisplayOverrides(
          course,
          saved.where((LibraryCourseData item) => item.id == course.id).firstOrNull,
        ),
      ...saved.where(
        (LibraryCourseData item) =>
            !baseCatalog.any((LibraryCourseData base) => base.id == item.id),
      ),
    ];
  }

  Future<void> _hydrateLargeCatalog(String stored, Completer<void> done) async {
    try {
      final Object? parsed = await compute(decodeLibraryCatalogJson, stored);
      final List<Object?> rows = parsed is List<Object?>
          ? parsed
          : parsed is List
          ? parsed.cast<Object?>()
          : const <Object?>[];
      final List<LibraryCourseData> decoded = <LibraryCourseData>[];
      for (int i = 0; i < rows.length; i++) {
        final Object? row = rows[i];
        if (row is Map) {
          try {
            decoded.add(_courseFromJson(Map<String, Object?>.from(row)));
          } catch (_) {}
        }
        if (i % 6 == 5) {
          await Future<void>.delayed(Duration.zero);
        }
      }
      final List<LibraryCourseData> healed = <LibraryCourseData>[];
      for (int i = 0; i < decoded.length; i++) {
        healed.add(
          _healDramaPlaceholderCover(_healInternalIdTitles(decoded[i])),
        );
        if (i % 4 == 3) {
          await Future<void>.delayed(Duration.zero);
        }
      }
      if (ref.mounted) {
        state = _assembleCatalog(pruneSubsumedDramaFlats(healed));
      }
    } catch (_) {
    } finally {
      if (!done.isCompleted) done.complete();
      if (identical(_hydrateDone, done.future)) {
        _hydrateDone = null;
      }
    }
  }

  /// Older builds sometimes persisted `bilibili-season-*` as the visible title.
  LibraryCourseData _healInternalIdTitles(LibraryCourseData course) {
    final String healed = libraryCourseDisplayTitle(course);
    if (healed == course.title.trim()) {
      return course;
    }
    if (!looksLikeInternalLibraryId(course.title) && course.title.trim().isNotEmpty) {
      return course;
    }
    return course.copyWith(title: healed);
  }

  /// Netdisk drama imports still ship `assets/img/app_icon.png` as cover —
  /// swap in curated Friends/etc. posters so home「最近看过」is not blank.
  LibraryCourseData _healDramaPlaceholderCover(LibraryCourseData course) {
    final bool coursePlaceholder = isPlaceholderCover(course.coverImage);
    if (!coursePlaceholder && isDisplayableCover(course.coverImage)) {
      return course;
    }
    final String? drama = dramaCoverForCourseSync(course);
    if (drama == null || drama.trim().isEmpty) {
      return course;
    }
    return course.copyWith(
      coverImage: drama,
      episodes: course.episodes
          .map((LibraryEpisodeItem episode) {
            if (!isPlaceholderCover(episode.coverImage) &&
                isDisplayableCover(episode.coverImage)) {
              return episode;
            }
            return episode.copyWith(coverImage: drama);
          })
          .toList(growable: false),
    );
  }

  LibraryCourseData _withBuiltInDisplayOverrides(
    LibraryCourseData course,
    LibraryCourseData? stored,
  ) {
    if (stored == null) return course;
    final List<LibraryEpisodeItem> episodes = [
      for (final LibraryEpisodeItem episode in course.episodes)
        _restoreEpisodeDisplay(episode, _findMatchingEpisode(stored.episodes, episode)),
    ];
    final int completedEpisodes = episodes
        .where((LibraryEpisodeItem item) => item.completed)
        .length;
    final int courseProgress = episodes.isEmpty
        ? course.progressPercent
        : (episodes.fold<int>(
                  0,
                  (int sum, LibraryEpisodeItem item) =>
                      sum + item.progressPercent,
                ) /
                episodes.length)
            .round();
    return course.copyWith(
      title: episodes.length == 1 && episodes.single.customTitle
          ? episodes.single.title
          : null,
      coverImage: episodes.length == 1 && episodes.single.customCover
          ? episodes.single.coverImage
          : null,
      episodes: episodes,
      // Built-in catalog used to drop watch progress on cold start.
      progressPercent: courseProgress > course.progressPercent
          ? courseProgress
          : (stored.progressPercent > 0
              ? stored.progressPercent
              : course.progressPercent),
      completedEpisodes: completedEpisodes > course.completedEpisodes
          ? completedEpisodes
          : (stored.completedEpisodes > 0
              ? stored.completedEpisodes
              : course.completedEpisodes),
      lastStudiedAtMs: stored.lastStudiedAtMs ?? course.lastStudiedAtMs,
      lastStudiedStr: (stored.lastStudiedAtMs ?? 0) > 0
          ? stored.lastStudiedStr
          : course.lastStudiedStr,
    );
  }

  LibraryEpisodeItem _restoreEpisodeDisplay(LibraryEpisodeItem episode, LibraryEpisodeItem? stored) {
    if (stored == null) return episode;
    return episode.copyWith(
      title: stored.customTitle ? stored.title : null,
      coverImage: stored.customCover ? stored.coverImage : null,
      customTitle: stored.customTitle,
      customCover: stored.customCover,
      completed: stored.completed || episode.completed,
      progressPercent: stored.progressPercent > episode.progressPercent
          ? stored.progressPercent
          : episode.progressPercent,
      lastWatchedStr: stored.progressPercent > 0
          ? stored.lastWatchedStr
          : episode.lastWatchedStr,
      progressTimeStr: stored.progressPercent > 0
          ? stored.progressTimeStr
          : episode.progressTimeStr,
      totalTimeStr: (stored.totalTimeStr ?? '').isNotEmpty
          ? stored.totalTimeStr
          : episode.totalTimeStr,
    );
  }

  bool _isFreeTrialCourse(LibraryCourseData course) {
    for (final LibraryEpisodeItem ep in course.episodes) {
      final String url = (ep.sourceUrl ?? '').trim();
      if (url.isEmpty) continue;
      final Map<String, String>? ids = BilibiliImport.extractIds(url);
      final String bvid = (ids?['bvid'] ?? '').trim();
      if (bvid.isNotEmpty && isFreeTrialBilibiliBvid(bvid)) return true;
    }
    return false;
  }

  int get personalVideoCourseCount {
    return state
        .where(
          (LibraryCourseData c) =>
              !_isFreeTrialCourse(c) &&
              c.id != OralCoreSeries.kSeriesId &&
              c.id != AmericanIpaCourse.kSeriesId &&
              c.id != BritishIpaCourse.kSeriesId &&
              c.id != PhonicsNessyCourse.kSeriesId,
        )
        .length;
  }

  Future<void> _upsertOfficialCourse(LibraryCourseData course) async {
    final int existingIndex = state.indexWhere(
      (LibraryCourseData item) => item.id == course.id,
    );
    if (existingIndex < 0) {
      state = <LibraryCourseData>[course, ...state];
      await _persistImportedCourses();
      return;
    }
    final LibraryCourseData previous = state[existingIndex];
    final LibraryCourseData merged = _mergeImportedCourse(
      previous: previous,
      incoming: course,
    );
    final List<LibraryCourseData> next = <LibraryCourseData>[...state];
    next[existingIndex] = merged;
    state = next;
    await _persistImportedCourses();
  }

  /// Official american_ipa_20 — shadowing-only skill course.
  Future<void> ensureAmericanIpaCourse() async {
    await _upsertOfficialCourse(AmericanIpaCourse.toLibraryCourse());
  }

  /// Official BBC British IPA — shadowing-only skill course.
  Future<void> ensureBritishIpaCourse() async {
    await _upsertOfficialCourse(BritishIpaCourse.toLibraryCourse());
  }

  /// Official Nessy phonics — shadowing-only skill course.
  Future<void> ensurePhonicsNessyCourse() async {
    await _upsertOfficialCourse(PhonicsNessyCourse.toLibraryCourse());
  }

  /// Official oral_core_9000 series — always allowed, does not consume personal slots.
  Future<void> ensureOralCoreCourse(OralCoreSeries series) async {
    await _upsertOfficialCourse(oralCoreSeriesToLibraryCourse(series));
  }

  Future<bool> importCourse(
    LibraryCourseData course, {
    /// Pro / video-module unlocks skip the free-tier personal slot cap.
    bool unlimitedPersonalLibrary = false,
  }) async {
    if (libraryCourses.any((LibraryCourseData item) => item.id == course.id)) {
      return false;
    }
    final int existingIndex = state.indexWhere(
      (LibraryCourseData item) => item.id == course.id,
    );
    // Free-tier personal video library: keep ≥15 slots (default 20 headroom).
    // Free-trial seeds do not consume personal slots; re-import refresh is OK.
    // IMPORTANT: Pro users must pass [unlimitedPersonalLibrary] — otherwise the
    // local cap still fires even when membership UI already shows Pro.
    if (!unlimitedPersonalLibrary &&
        existingIndex < 0 &&
        !_isFreeTrialCourse(course) &&
        personalVideoCourseCount >= kFreePersonalUploadSlotsMin + 5) {
      throw StateError(
        '个人视频课已达上限（${kFreePersonalUploadSlotsMin + 5}）；'
        '开通高级会员可继续导入，也可删除旧视频腾出导入位。'
        '已加入的免费体验课不会变为付费。',
      );
    }
    if (existingIndex >= 0) {
      // Re-importing the same Bilibili / online course should refresh media
      // paths (local download + cover) while keeping learning progress +
      // user-renamed titles/covers.
      final LibraryCourseData previous = state[existingIndex];
      final LibraryCourseData merged = _mergeImportedCourse(
        previous: previous,
        incoming: course,
      );
      final List<LibraryCourseData> next = <LibraryCourseData>[...state];
      next[existingIndex] = merged;
      state = next;
      await _persistImportedCourses();
      return true;
    }
    state = <LibraryCourseData>[course, ...state];
    await _persistImportedCourses();
    return true;
  }

  /// Upsert cloud / feed courses ahead of local imports (plan content order).
  Future<void> mergeCloudCourses(List<LibraryCourseData> cloudCourses) async {
    await _waitUntilCatalogHydrated();
    // Drop previously synced placeholder「云课程」(slow-english-demo etc.).
    final List<LibraryCourseData> withoutPlaceholders = state
        .where((LibraryCourseData c) => !isPlaceholderLibraryCourse(c))
        .toList(growable: false);
    if (cloudCourses.isEmpty) {
      if (withoutPlaceholders.length != state.length) {
        state = withoutPlaceholders;
        await _persistImportedCourses();
      }
      return;
    }
    final Set<String> cloudIds = cloudCourses
        .map((LibraryCourseData c) => c.id)
        .toSet();
    final List<LibraryCourseData> locals = withoutPlaceholders
        .where((LibraryCourseData c) => !cloudIds.contains(c.id))
        .toList(growable: false);
    // Plan order: cloud catalog → local imports → YouTube imports.
    final List<LibraryCourseData> localOnly = locals
        .where(
          (LibraryCourseData c) =>
              c.sourceLabel.trim().toLowerCase() != 'youtube' &&
              !c.id.startsWith('youtube-'),
        )
        .toList(growable: false);
    final List<LibraryCourseData> youtube = locals
        .where(
          (LibraryCourseData c) =>
              c.sourceLabel.trim().toLowerCase() == 'youtube' ||
              c.id.startsWith('youtube-'),
        )
        .toList(growable: false);
    // Keep materialized local softsubs (Documents/netdisk|bilibili) when cloud
    // catalog still points at /api/imports — otherwise every sync undoes play-time
    // materialize and softsubs look "missing" again.
    final Map<String, LibraryCourseData> previousById = <String, LibraryCourseData>{
      for (final LibraryCourseData c in withoutPlaceholders) c.id: c,
    };
    final List<LibraryCourseData> mergedCloud = cloudCourses
        .map(
          (LibraryCourseData cloud) =>
              _preserveLocalSoftsubPaths(cloud, previousById[cloud.id]),
        )
        .toList(growable: false);
    // Collapse stale flat link-* netdisk tiles under netdisk-series / curated.
    final List<LibraryCourseData> combined = pruneSubsumedDramaFlats(
      <LibraryCourseData>[...mergedCloud, ...localOnly, ...youtube],
    );
    state = combined;
    await _persistImportedCourses();
  }

  /// Replace ephemeral OSS highlight course (not written to Hive imports).
  Future<void> upsertDramaHighlightsCourse(LibraryCourseData course) async {
    await _waitUntilCatalogHydrated();
    final List<LibraryCourseData> next = state
        .where((LibraryCourseData c) => c.id != course.id)
        .toList(growable: true);
    next.insert(0, course);
    state = pruneSubsumedDramaFlats(next);
  }

  Future<void> syncCloudCatalogFromApi() async {
    try {
      // Lazy import avoided — caller uses acquire API via daily feed / home.
    } catch (_) {}
  }

  Future<void> relinkDirectory({
    required CourseDirectoryRelinkPlan plan,
    required Map<String, String> selections,
    required Set<String> addedVideoPaths,
    AsrSubtitleCache subtitleCache = const AsrSubtitleCache(),
  }) async {
    for (final String path in <String>{
      ...selections.values,
      ...addedVideoPaths,
    }) {
      if (!File(path).existsSync()) {
        throw StateError('部分文件已移动或无法访问，请重新扫描。');
      }
    }
    final int index = state.indexWhere(
      (LibraryCourseData item) => item.id == plan.course.id,
    );
    if (index < 0) throw StateError('课程已被删除，请重新打开。');
    final LibraryCourseData current = state[index];
    if (!plan.isCurrent(current)) throw StateError('课程资源已变化，请重新扫描。');
    final LibraryCourseData updated = plan.apply(
      current,
      selections,
      addedVideoPaths,
    );
    // Persist before publishing, so a failed write cannot leave a partial update.
    final List<LibraryCourseData> next = <LibraryCourseData>[...state];
    next[index] = updated;
    if (Hive.isBoxOpen('prefs')) {
      await Hive.box<String>('prefs').put(
        _libraryCatalogStorageKey,
        jsonEncode(next.map(_serializeCourse).toList()),
      );
    }
    state = next;
    for (final LibraryEpisodeItem episode in current.episodes) {
      final String? oldPath = episode.videoAsset;
      final String? newPath = selections[oldPath];
      if (oldPath == null || newPath == null || oldPath == newPath) continue;
      try {
        await subtitleCache.relinkVideo(
          episodeId: episode.id,
          oldPath: oldPath,
          newPath: newPath,
        );
      } catch (_) {
        // Optional cache metadata must never prevent a confirmed directory move.
      }
    }
  }

  Future<void> updateCoursesMetadata({
    required Set<String> courseIds,
    String? title,
    String? sourceLabel,
    String? coverImage,
  }) async {
    if (courseIds.isEmpty) {
      return;
    }
    state = state
        .map((LibraryCourseData course) {
          if (!courseIds.contains(course.id)) {
            return course;
          }
          final String? name =
              title == null || title.trim().isEmpty ? null : title.trim();
          return course.copyWith(
            title: name,
            // Single-video cards show the episode title, so rename it too.
            episodes: name != null && course.episodes.length == 1
                ? <LibraryEpisodeItem>[
                    course.episodes.single.copyWith(
                      title: name,
                      customTitle: true,
                    ),
                  ]
                : null,
            sourceLabel: sourceLabel == null || sourceLabel.trim().isEmpty
                ? null
                : sourceLabel.trim(),
            coverImage: coverImage == null || coverImage.trim().isEmpty
                ? null
                : coverImage.trim(),
          );
        })
        .toList(growable: false);
    await _persistImportedCourses();
  }

  Future<void> updateEpisodeDisplay({
    required String courseId,
    required String episodeId,
    String? title,
    String? cover,
  }) async {
    final String? name = title?.trim();
    final String? image = cover?.trim();
    if (name == '' || image == '') return;
    LibraryCourseData? updatedCourse;
    LibraryEpisodeItem? updatedEpisode;
    state = [
      for (final LibraryCourseData course in state)
        if (course.id == courseId && course.episodes.any((ep) => ep.id == episodeId))
          () {
            final LibraryCourseData next = course.copyWith(
              // 「修改视频标题」must update the visible course card too — otherwise
              // home/library keep showing bilibili-season-* while 复习计划 already
              // has the renamed episode label.
              title: name,
              coverImage: course.episodes.length == 1 ? image : null,
              episodes: [
                for (final LibraryEpisodeItem ep in course.episodes)
                  if (ep.id == episodeId)
                    ep.copyWith(
                      title: name,
                      coverImage: image,
                      customTitle: name != null ? true : null,
                      customCover: image != null ? true : null,
                    )
                  else
                    ep,
              ],
            );
            updatedCourse = next;
            updatedEpisode = next.episodes.firstWhere((ep) => ep.id == episodeId);
            return next;
          }()
        else
          course,
    ];
    await _persistImportedCourses();
    final LibraryCourseData? course = updatedCourse;
    final LibraryEpisodeItem? episode = updatedEpisode;
    if (name != null && course != null && episode != null) {
      // Keep homepage 复习计划 title in sync with the renamed video.
      unawaited(_syncCoursePlanTitle(course: course, episode: episode, title: name));
      // Push renamed title into personal-import cloud so restore/resync cannot
      // put the Bilibili original title back.
      unawaited(
        _pushRenamedPersonalImportTitle(course: course, episode: episode),
      );
    }
  }

  Future<void> _syncCoursePlanTitle({
    required LibraryCourseData course,
    required LibraryEpisodeItem episode,
    required String title,
  }) async {
    try {
      final CoursePlanNotifier plans = ref.read(coursePlanProvider.notifier);
      final CoursePlan? active = ref.read(coursePlanProvider).active;
      if (active == null) return;
      final bool matches = active.sourceId == episode.id ||
          active.sourceId == course.id ||
          active.courseId == course.id ||
          active.courseId == episode.id;
      if (!matches) return;
      await plans.updateActive((CoursePlan plan) => plan.copyWith(title: title));
    } catch (_) {}
  }

  Future<void> _pushRenamedPersonalImportTitle({
    required LibraryCourseData course,
    required LibraryEpisodeItem episode,
  }) async {
    try {
      final AuthSessionState auth = ref.read(authSessionProvider);
      if (!auth.isLoggedIn) return;
      final AcquireApiClient api = ref.read(acquireApiClientProvider);
      final String? sourceUrl = (episode.sourceUrl ?? '').trim().isNotEmpty
          ? episode.sourceUrl!.trim()
          : null;
      final BilibiliSharedSubtitleIds? ids = resolveBilibiliSharedSubtitleIds(
        sourceKey: bilibiliEpisodeCacheKey(
          course: course,
          episode: episode,
          sourceUrl: sourceUrl,
          videoAsset: episode.videoAsset,
        ),
        sourceUrl: sourceUrl,
        course: course,
        episode: episode,
      );
      if (ids == null) return;
      final String watchUrl = (sourceUrl ?? '').trim().isNotEmpty
          ? sourceUrl!.trim()
          : BilibiliImport.watchUrl(bvid: ids.bvid, page: ids.page);
      final String externalId = ids.page <= 1
          ? ids.bvid
          : '${ids.bvid}-p${ids.page.toString().padLeft(2, '0')}';
      await api.upsertPersonalImport(
        source: 'bilibili',
        externalId: externalId,
        title: episode.title.trim().isEmpty ? course.title.trim() : episode.title.trim(),
        watchUrl: watchUrl,
        durationSec: (episode.durationMinutes * 60).clamp(1, 86400),
      );
    } catch (_) {}
  }

  /// Update course poster; only fill placeholder episode covers.
  Future<void> updateCourseCover({
    required String courseId,
    required String coverImage,
  }) async {
    final String next = coverImage.trim();
    if (next.isEmpty) {
      return;
    }
    bool changed = false;
    state = state.map((LibraryCourseData course) {
      if (course.id != courseId) {
        return course;
      }
      // 值没变就别换新对象：以前这里无条件 copyWith + 换整张列表，
      // 导致"封面组件挂载 → 写目录 → 目录换新实例 → 页面重建 → 再挂载"
      // 的正反馈，真机上看就是稳定每 2 秒一帧 130~180ms 的卡顿。
      if (course.coverImage.trim() == next &&
          course.episodes.every((LibraryEpisodeItem episode) {
            final String existing = episode.coverImage.trim();
            final bool placeholder = existing.isEmpty ||
                existing.startsWith('assets/') ||
                existing == 'assets/img/app_icon.png';
            return !placeholder || existing == next;
          })) {
        return course;
      }
      changed = true;
      return course.copyWith(
        coverImage: next,
        episodes: course.episodes
            .map((LibraryEpisodeItem episode) {
              final String existing = episode.coverImage.trim();
              final bool placeholder =
                  existing.isEmpty ||
                  existing.startsWith('assets/') ||
                  existing == 'assets/img/app_icon.png';
              return placeholder
                  ? episode.copyWith(coverImage: next)
                  : episode;
            })
            .toList(growable: false),
      );
    }).toList(growable: false);
    if (changed) {
      await _persistImportedCourses();
    }
  }

  /// Point a single-episode Bilibili course at a local media file.
  ///
  /// Never stamps one MP4 onto every member of a 合集/分P course.
  Future<void> updateCourseVideoAsset({
    required String courseId,
    required String videoAsset,
  }) async {
    final String next = videoAsset.trim();
    if (next.isEmpty) {
      return;
    }
    bool changed = false;
    state = state.map((LibraryCourseData course) {
      if (course.id != courseId) {
        return course;
      }
      if (course.episodes.length > 1) {
        // Multi-episode courses must update per episode via
        // [updateEpisodeLocalMedia] / prepare-on-play.
        return course;
      }
      changed = true;
      return course.copyWith(
        episodes: course.episodes
            .map(
              (LibraryEpisodeItem episode) => episode.copyWith(
                videoAsset: next,
                videoMissing: false,
              ),
            )
            .toList(growable: false),
      );
    }).toList(growable: false);
    if (changed) {
      await _persistImportedCourses();
    }
  }

  /// After TTL purge of Documents/netdisk_media, point episodes back to remote
  /// play URLs so the next open re-downloads instead of a broken local path.
  Future<int> revertPurgedNetdiskLocalVideos(Iterable<String> deletedPaths) async {
    final Set<String> deleted = deletedPaths
        .map((String p) => p.trim())
        .where((String p) => p.isNotEmpty)
        .toSet();
    if (deleted.isEmpty) {
      return 0;
    }
    bool changed = false;
    int count = 0;
    state = state.map((LibraryCourseData course) {
      final List<LibraryEpisodeItem> episodes = course.episodes.map((
        LibraryEpisodeItem episode,
      ) {
        final String asset = (episode.videoAsset ?? '').trim();
        if (asset.isEmpty || !deleted.contains(asset)) {
          return episode;
        }
        final String? remote = (episode.sourceUrl ?? '').trim().isNotEmpty
            ? episode.sourceUrl!.trim()
            : null;
        changed = true;
        count += 1;
        return episode.copyWith(
          videoAsset: remote,
          videoMissing: remote == null || remote.isEmpty,
        );
      }).toList(growable: false);
      return course.copyWith(episodes: episodes);
    }).toList(growable: false);
    if (changed) {
      await _persistImportedCourses();
    }
    return count;
  }

  /// Persist one Bilibili episode's local video / subs / cover after download.
  Future<void> updateEpisodeLocalMedia({
    required String courseId,
    required String episodeId,
    String? videoAsset,
    String? sourceUrl,
    String? enSubtitlePath,
    String? zhSubtitlePath,
    String? coverImage,
    bool? videoMissing,
    bool clearSubtitles = false,
  }) async {
    bool changed = false;
    state = state.map((LibraryCourseData course) {
      if (course.id != courseId) {
        return course;
      }
      final List<LibraryEpisodeItem> episodes = course.episodes.map((
        LibraryEpisodeItem episode,
      ) {
        if (episode.id != episodeId) {
          return episode;
        }
        changed = true;
        // Preserve watch URL when downloading overwrites videoAsset with MP4.
        String? nextSource = (sourceUrl ?? '').trim().isNotEmpty
            ? sourceUrl!.trim()
            : episode.sourceUrl;
        final String? previousAsset = episode.videoAsset?.trim();
        if ((nextSource == null || nextSource.isEmpty) &&
            previousAsset != null &&
            (BilibiliImport.isWatchPageUrl(previousAsset) ||
                BilibiliImport.looksLikeBilibiliInput(previousAsset))) {
          nextSource = previousAsset;
        }
        // Explicit clear must drop bilibili/ + episode_subtitles poison links
        // (串台). Only keep remote `/media` / http tracks and netdisk paths.
        bool isRemoteOrNetdiskSubtitle(String? path) {
          final String value = (path ?? '').trim();
          if (value.isEmpty || !isUsableSubtitlePath(value)) {
            return false;
          }
          if (isRemoteSubtitlePath(value)) {
            return true;
          }
          return value.contains(
                '${Platform.pathSeparator}netdisk${Platform.pathSeparator}',
              ) ||
              value.contains('/netdisk/') ||
              value.contains(r'\netdisk\');
        }

        String? acceptForEpisode(String? path) {
          return acceptEpisodeSubtitlePath(
            path: path,
            sourceUrl: nextSource ?? episode.sourceUrl,
            episode: episode,
            videoAsset: (videoAsset ?? '').trim().isNotEmpty
                ? videoAsset
                : episode.videoAsset,
          );
        }

        final String? nextEn;
        final String? nextZh;
        if (clearSubtitles) {
          // Intentional wipe (串台 / reset): do not preserve local bilibili CC.
          nextEn = isRemoteOrNetdiskSubtitle(enSubtitlePath)
              ? enSubtitlePath!.trim()
              : (isRemoteOrNetdiskSubtitle(episode.enSubtitleAsset)
                    ? episode.enSubtitleAsset
                    : null);
          nextZh = isRemoteOrNetdiskSubtitle(zhSubtitlePath)
              ? zhSubtitlePath!.trim()
              : (isRemoteOrNetdiskSubtitle(episode.cnSubtitleAsset)
                    ? episode.cnSubtitleAsset
                    : null);
        } else {
          nextEn = acceptForEpisode(enSubtitlePath) ??
              acceptForEpisode(episode.enSubtitleAsset);
          nextZh = acceptForEpisode(zhSubtitlePath) ??
              acceptForEpisode(episode.cnSubtitleAsset);
        }
        final List<LibrarySubtitleTrackItem> tracks =
            <LibrarySubtitleTrackItem>[
              if (isUsableSubtitlePath(nextEn))
                LibrarySubtitleTrackItem(
                  languageCode: 'en',
                  languageLabel: 'English',
                  path: nextEn!,
                ),
              if (isUsableSubtitlePath(nextZh))
                LibrarySubtitleTrackItem(
                  languageCode: 'zh',
                  languageLabel: '中文',
                  path: nextZh!,
                ),
            ];
        return episode.copyWith(
          videoAsset: (videoAsset ?? '').trim().isNotEmpty
              ? videoAsset!.trim()
              : episode.videoAsset,
          sourceUrl: nextSource,
          videoMissing: videoMissing,
          enSubtitleAsset: nextEn,
          cnSubtitleAsset: nextZh,
          hasEnglishSubtitles: isUsableSubtitlePath(nextEn),
          hasChineseSubtitles: isUsableSubtitlePath(nextZh),
          coverImage: !episode.customCover && (coverImage ?? '').trim().isNotEmpty
              ? coverImage!.trim()
              : episode.coverImage,
          subtitleTracks: tracks.isNotEmpty
              ? tracks
              : (clearSubtitles
                    ? const <LibrarySubtitleTrackItem>[]
                    : episode.subtitleTracks),
        );
      }).toList(growable: false);
      return course.copyWith(episodes: episodes);
    }).toList(growable: false);
    if (changed) {
      await _persistImportedCourses();
    }
  }

  /// Re-attach ASR `episode_subtitles/{id}/en.srt|zh.srt` onto the library row.
  Future<void> relinkEpisodeSubtitleFiles({
    required String episodeId,
    bool clearChineseIfMissing = false,
    bool clearEnglishIfMissing = false,
  }) async {
    final String id = episodeId.trim();
    if (id.isEmpty) {
      return;
    }
    LibraryCourseData? course;
    for (final LibraryCourseData c in state) {
      if (c.episodes.any((LibraryEpisodeItem e) => e.id == id)) {
        course = c;
        break;
      }
    }
    if (course == null) {
      return;
    }
    final Directory root = await getApplicationSupportDirectory();
    final ({String? en, String? zh}) paths = _episodeSubtitleDiskPaths(
      root: root,
      episodeId: id,
    );
    final bool hasEn = isUsableSubtitlePath(paths.en);
    final bool hasZh = isUsableSubtitlePath(paths.zh);
    await updateEpisodeLocalMedia(
      courseId: course.id,
      episodeId: id,
      enSubtitlePath: hasEn
          ? paths.en
          : (clearEnglishIfMissing ? '' : null),
      zhSubtitlePath: hasZh
          ? paths.zh
          : (clearChineseIfMissing ? '' : null),
      clearSubtitles: false,
    );
    // Empty-string paths above won't clear via isUsableSubtitlePath — force.
    if ((clearChineseIfMissing && !hasZh) ||
        (clearEnglishIfMissing && !hasEn)) {
      state = state.map((LibraryCourseData c) {
        if (c.id != course!.id) {
          return c;
        }
        return c.copyWith(
          episodes: c.episodes.map((LibraryEpisodeItem e) {
            if (e.id != id) {
              return e;
            }
            final String? nextEn = clearEnglishIfMissing && !hasEn
                ? null
                : (hasEn ? paths.en : e.enSubtitleAsset);
            final String? nextZh = clearChineseIfMissing && !hasZh
                ? null
                : (hasZh ? paths.zh : e.cnSubtitleAsset);
            return e.copyWith(
              enSubtitleAsset: nextEn,
              cnSubtitleAsset: nextZh,
              hasEnglishSubtitles: isUsableSubtitlePath(nextEn),
              hasChineseSubtitles: isUsableSubtitlePath(nextZh),
            );
          }).toList(growable: false),
        );
      }).toList(growable: false);
      await _persistImportedCourses();
    }
  }

  /// Scan every episode and re-attach on-disk ASR + official softsubs.
  ///
  /// Prefer `episode_subtitles/{id}/en.srt|zh.srt` when present; otherwise
  /// rediscover B站 official files under `bilibili/<BV>/`. Call on bootstrap
  /// so library chips stay linked even after a bad clear.
  Future<int> relinkAllEpisodeSubtitleFiles() async {
    await _waitUntilCatalogHydrated();
    final Directory root = await getApplicationSupportDirectory();
    bool changed = false;
    int walked = 0;
    final List<LibraryCourseData> nextCourses = <LibraryCourseData>[];
    for (final LibraryCourseData course in state) {
      final List<LibraryEpisodeItem> episodes = <LibraryEpisodeItem>[];
      for (final LibraryEpisodeItem episode in course.episodes) {
        if (walked++ % 8 == 0) {
          await Future<void>.delayed(Duration.zero);
        }
        final ({String? en, String? zh}) disk = _episodeSubtitleDiskPaths(
          root: root,
          episodeId: episode.id,
        );
        final bool hasAsrEn = isUsableSubtitlePath(disk.en);
        final bool hasAsrZh = isUsableSubtitlePath(disk.zh);
        final String? sourceKey = bilibiliEpisodeCacheKey(
          course: course,
          episode: episode,
          sourceUrl: episode.sourceUrl,
          videoAsset: episode.videoAsset,
        );
        final String? source = bilibiliSourceForEpisode(
          course: course,
          episode: episode,
          videoAsset: episode.videoAsset,
        );
        // Official B站 softsubs win over ASR when both exist — but only if
        // they belong to this BV/page (accept gate blocks 串台).
        String? nextEn = acceptEpisodeSubtitlePath(
          path: await existingOfficialBilibiliSubtitle(
            idKey: sourceKey,
            fileName: 'en.srt',
          ),
          sourceUrl: source ?? episode.sourceUrl,
          course: course,
          episode: episode,
          videoAsset: episode.videoAsset,
          sourceKey: sourceKey,
        );
        String? nextZh = acceptEpisodeSubtitlePath(
          path: await existingOfficialBilibiliSubtitle(
            idKey: sourceKey,
            fileName: 'zh.srt',
          ),
          sourceUrl: source ?? episode.sourceUrl,
          course: course,
          episode: episode,
          videoAsset: episode.videoAsset,
          sourceKey: sourceKey,
        );
        nextEn ??= acceptEpisodeSubtitlePath(
          path: episode.enSubtitleAsset,
          sourceUrl: source ?? episode.sourceUrl,
          course: course,
          episode: episode,
          videoAsset: episode.videoAsset,
          sourceKey: sourceKey,
        );
        nextZh ??= acceptEpisodeSubtitlePath(
          path: episode.cnSubtitleAsset,
          sourceUrl: source ?? episode.sourceUrl,
          course: course,
          episode: episode,
          videoAsset: episode.videoAsset,
          sourceKey: sourceKey,
        );
        // ASR episode_subtitles only when source.key fingerprint matches.
        if (nextEn == null && hasAsrEn) {
          final PersistedBilingualSubtitleFiles? located =
              await locatePersistedBilingualSubtitleFiles(
            episodeId: episode.id,
            sourceKey: sourceKey,
            videoFingerprint: videoFileFingerprint(episode.videoAsset),
          );
          nextEn = located?.englishPath;
        }
        if (nextZh == null && hasAsrZh) {
          final PersistedBilingualSubtitleFiles? located =
              await locatePersistedBilingualSubtitleFiles(
            episodeId: episode.id,
            sourceKey: sourceKey,
            videoFingerprint: videoFileFingerprint(episode.videoAsset),
          );
          nextZh = located?.chinesePath;
        }
        final bool enFlag = isUsableSubtitlePath(nextEn);
        final bool zhFlag = isUsableSubtitlePath(nextZh);
        final bool tracksStale = episode.subtitleTracks.any(
          (LibrarySubtitleTrackItem t) => !isUsableSubtitlePath(t.path),
        );
        if (nextEn == episode.enSubtitleAsset &&
            nextZh == episode.cnSubtitleAsset &&
            enFlag == episode.hasEnglishSubtitles &&
            zhFlag == episode.hasChineseSubtitles &&
            !tracksStale) {
          episodes.add(episode);
          continue;
        }
        changed = true;
        episodes.add(
          episode.copyWith(
            enSubtitleAsset: nextEn,
            cnSubtitleAsset: nextZh,
            hasEnglishSubtitles: enFlag,
            hasChineseSubtitles: zhFlag,
            subtitleTracks: <LibrarySubtitleTrackItem>[
              if (enFlag)
                LibrarySubtitleTrackItem(
                  languageCode: 'en',
                  languageLabel: 'English',
                  path: nextEn!,
                ),
              if (zhFlag)
                LibrarySubtitleTrackItem(
                  languageCode: 'zh',
                  languageLabel: '中文',
                  path: nextZh!,
                ),
            ],
          ),
        );
      }
      nextCourses.add(course.copyWith(episodes: episodes));
    }
    if (!changed) {
      return 0;
    }
    state = nextCourses;
    await _persistImportedCourses();
    return nextCourses.fold<int>(
      0,
      (int sum, LibraryCourseData c) =>
          sum +
          c.episodes
              .where(
                (LibraryEpisodeItem e) =>
                    isUsableSubtitlePath(e.enSubtitleAsset) ||
                    isUsableSubtitlePath(e.cnSubtitleAsset),
              )
              .length,
    );
  }

  ({String? en, String? zh}) _episodeSubtitleDiskPaths({
    required Directory root,
    required String episodeId,
  }) {
    final String safeId = episodeId
        .trim()
        .replaceAll(RegExp(r'[\\/:*?"<>|]+'), '_');
    if (safeId.isEmpty) {
      return (en: null, zh: null);
    }
    final Directory dir = Directory(
      '${root.path}${Platform.pathSeparator}episode_subtitles'
      '${Platform.pathSeparator}$safeId',
    );
    return (
      en: '${dir.path}${Platform.pathSeparator}en.srt',
      zh: '${dir.path}${Platform.pathSeparator}zh.srt',
    );
  }

  Future<void> updateEpisodeProgress({
    required String episodeId,
    required Duration position,
    required Duration duration,
    DateTime? occurredAt,
  }) async {
    if (duration <= Duration.zero || position <= Duration.zero) {
      return;
    }
    final int nextProgress =
        ((position.inMilliseconds * 100) / duration.inMilliseconds)
            .round()
            .clamp(0, 100);
    final int studiedAtMs =
        (occurredAt ?? DateTime.now()).millisecondsSinceEpoch;
    // Playback calls this on every position event. Skip the catalog copy and
    // Hive JSON rewrite until progress moves 5% or 10s, or the episode ends.
    if (_progressGateEpisodeId == episodeId &&
        nextProgress < 100 &&
        _progressGatePercent >= 0 &&
        nextProgress < _progressGatePercent + 5 &&
        studiedAtMs - _progressGateAtMs < 10000) {
      return;
    }
    bool changed = false;
    final List<LibraryCourseData> updated = state
        .map((LibraryCourseData course) {
          final LibraryEpisodeItem? current = course.episodes
              .where((LibraryEpisodeItem item) => item.id == episodeId)
              .firstOrNull;
          if (current == null) return course;
          final bool progressChanged = nextProgress > current.progressPercent;
          // Record rewatching too, without writing to disk on every video tick.
          final bool refreshRecency =
              _lastStudiedCourseId != course.id ||
              course.lastStudiedAtMs == null ||
              studiedAtMs - course.lastStudiedAtMs! >= 10000;
          _lastStudiedCourseId = course.id;
          if (!progressChanged && !refreshRecency) return course;
          changed = true;
          if (!progressChanged) {
            return course.copyWith(
              lastStudiedAtMs: studiedAtMs,
              lastStudiedStr: '刚刚学习',
            );
          }
          final List<LibraryEpisodeItem> episodes = course.episodes
              .map(
                (LibraryEpisodeItem item) => item.id == episodeId
                    ? item.copyWith(
                        progressPercent: nextProgress,
                        completed: nextProgress == 100,
                        lastWatchedStr: '刚刚学习',
                        progressTimeStr: _formatDuration(position),
                        totalTimeStr: _formatDuration(duration),
                      )
                    : item,
              )
              .toList(growable: false);
          final int completedEpisodes = episodes
              .where((LibraryEpisodeItem item) => item.completed)
              .length;
          final int courseProgress =
              (episodes.fold<int>(0, (int sum, LibraryEpisodeItem item) {
                        return sum + item.progressPercent;
                      }) /
                      episodes.length)
                  .round();
          return course.copyWith(
            episodes: episodes,
            progressPercent: courseProgress,
            completedEpisodes: completedEpisodes,
            lastStudiedStr: '刚刚学习',
            lastStudiedAtMs: studiedAtMs,
          );
        })
        .toList(growable: false);
    if (episodeId != _progressGateEpisodeId ||
        nextProgress >= _progressGatePercent) {
      _progressGatePercent = nextProgress;
    }
    _progressGateEpisodeId = episodeId;
    _progressGateAtMs = studiedAtMs;
    if (changed) {
      state = updated;
      await _persistImportedCourses(compact: false);
      // Finished episode + favorited words from it → keep them on FSRS.
      if (nextProgress == 100) {
        try {
          final WordBookNotifier book = ref.read(wordBookProvider.notifier);
          for (final WordEntry w in ref.read(wordBookProvider)) {
            if (!w.favorite) continue;
            if (w.occurrences.any(
              (WordOccurrence o) => o.episodeId == episodeId,
            )) {
              book.enrollForReview(w.word);
            }
          }
        } catch (_) {}
      }
    }
  }

  String _formatDuration(Duration duration) {
    final int totalSeconds = duration.inSeconds;
    final int minutes = totalSeconds ~/ 60;
    final int seconds = totalSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  Future<void> deleteCourses(Set<String> courseIds) async {
    if (courseIds.isEmpty) {
      return;
    }
    final List<LibraryCourseData> removedCourses = state
        .where((LibraryCourseData course) => courseIds.contains(course.id))
        .toList(growable: false);
    state = state
        .where((LibraryCourseData course) => !courseIds.contains(course.id))
        .toList(growable: false);
    await _deleteManagedImportDirectories(removedCourses);
    await _persistImportedCourses();
  }

  Future<bool> importCourseFromMatches({
    required List<ImportMatchRow> rows,
    required String videoFolder,
    required String subtitleFolder,
    String sourceLabel = '本地资源',
    String? targetCourseId,
    String? courseTitle,
    String spokenLanguage = '',
  }) async {
    if (rows.isEmpty) {
      return false;
    }

    final LibraryCourseData? targetCourse = targetCourseId == null
        ? null
        : state
              .where((LibraryCourseData item) => item.id == targetCourseId)
              .firstOrNull;
    if (targetCourseId != null && targetCourse == null) {
      return false;
    }

    final String courseId =
        targetCourse?.id ?? _buildCourseId(videoFolder, rows);
    final List<ImportMatchRow> newRows = targetCourse == null
        ? rows
        : rows
              .where(
                (ImportMatchRow row) => !targetCourse.episodes.any(
                  (LibraryEpisodeItem episode) =>
                      episode.videoAsset == row.videoPath,
                ),
              )
              .toList(growable: false);
    if (newRows.isEmpty) {
      return false;
    }
    final Set<String> occupiedIds =
        targetCourse?.episodes.map((LibraryEpisodeItem e) => e.id).toSet() ??
        <String>{};
    final List<LibraryEpisodeItem> episodes = <LibraryEpisodeItem>[
      for (int index = 0; index < newRows.length; index++)
        _buildEpisodeItem(
          newRows[index],
          courseId: courseId,
          episodeId: _buildEpisodeId(
            courseId,
            newRows[index],
            (targetCourse?.episodes.length ?? 0) + index,
            occupiedIds,
          ),
          coverImage: '',
        ),
    ];

    if (targetCourse != null) {
      final List<LibraryEpisodeItem> mergedEpisodes = <LibraryEpisodeItem>[
        ...targetCourse.episodes,
        ...episodes,
      ];
      state = state
          .map(
            (LibraryCourseData course) => course.id == targetCourse.id
                ? course.copyWith(
                    description: '已导入课程 ${mergedEpisodes.length} 集',
                    totalEpisodes: mergedEpisodes.length,
                    episodes: mergedEpisodes,
                    spokenLanguage: spokenLanguage.trim().isEmpty
                        ? course.spokenLanguage
                        : spokenLanguage.trim(),
                    videoDirectories: <String>{
                      ...course.videoDirectories,
                      videoFolder,
                    }.where((String path) => path.isNotEmpty).toList(),
                    subtitleDirectories: <String>{
                      ...course.subtitleDirectories,
                      subtitleFolder,
                    }.where((String path) => path.isNotEmpty).toList(),
                  )
                : course,
          )
          .toList(growable: false);
      await _persistImportedCourses();
      return true;
    }

    return importCourse(
      LibraryCourseData(
        id: courseId,
        videoDirectories: videoFolder.isEmpty
            ? const <String>[]
            : <String>[videoFolder],
        subtitleDirectories: subtitleFolder.isEmpty
            ? const <String>[]
            : <String>[subtitleFolder],
        title: courseTitle == null || courseTitle.trim().isEmpty
            ? _buildCourseTitle(videoFolder, rows)
            : courseTitle.trim(),
        description: '已导入课程 ${episodes.length} 集',
        sourceLabel: sourceLabel,
        spokenLanguage: spokenLanguage.trim(),
        coverImage: '',
        level: '自定义',
        category: '自选课程',
        progressPercent: 0,
        totalWords: 0,
        completedEpisodes: 0,
        totalEpisodes: episodes.length,
        lastStudiedStr: '刚刚导入',
        rating: 4.7,
        episodes: episodes,
      ),
    );
  }

  Timer? _persistDebounce;
  bool _persistDirty = false;

  /// 播放中的进度更新每几秒一次，每次都整库序列化会在 UI isolate 上抖帧；
  /// 这里把非 compact（进度类）写入合并成 4 秒一次，并在应用退到后台时立即落盘。
  Future<void> _persistImportedCourses({bool compact = true}) async {
    if (!compact) {
      _persistDirty = true;
      _persistDebounce?.cancel();
      _persistDebounce = Timer(const Duration(seconds: 4), () {
        _persistDirty = false;
        unawaited(_persistImportedCoursesNow(compact: false));
      });
      return;
    }
    _persistDebounce?.cancel();
    _persistDirty = false;
    await _persistImportedCoursesNow(compact: compact);
  }

  /// 立即落盘（生命周期暂停时调用）。
  Future<void> flushPendingProgress() async {
    if (!_persistDirty) return;
    _persistDebounce?.cancel();
    _persistDirty = false;
    await _persistImportedCoursesNow(compact: false);
  }

  Future<void> _persistImportedCoursesNow({bool compact = true}) async {
    await _waitUntilCatalogHydrated();
    if (!Hive.isBoxOpen('prefs')) {
      return;
    }

    // Persist imported courses AND built-in courses that already have watch
    // progress / recency, otherwise "最近看过" resets after every cold start.
    final List<Map<String, Object?>> importedCourses = state
        .where(
          (LibraryCourseData course) =>
              course.episodes.any(
                (LibraryEpisodeItem episode) =>
                    episode.customTitle ||
                    episode.customCover ||
                    episode.progressPercent > 0 ||
                    episode.completed,
              ) ||
              (course.lastStudiedAtMs ?? 0) > 0 ||
              course.progressPercent > 0 ||
              !libraryCourses.any(
                (LibraryCourseData base) => base.id == course.id,
              ),
        )
        .map(_serializeCourse)
        .toList(growable: false);

    if (importedCourses.isEmpty) {
      await Hive.box<String>('prefs').delete(_libraryCatalogStorageKey);
      return;
    }

    final Box<String> box = Hive.box<String>('prefs');
    final String payload = jsonEncode(importedCourses);
    await box.put(_libraryCatalogStorageKey, payload);
    // Catalog JSON rewrites leave dead space; compact when large.
    // Progress ticks skip compact — boxing a large catalog stalls playback.
    if (compact && payload.length > 256 * 1024) {
      try {
        await box.compact();
      } catch (_) {}
    }
  }

  Map<String, Object?> _serializeCourse(LibraryCourseData course) {
    return <String, Object?>{
      'id': course.id,
      'videoDirectories': course.videoDirectories,
      'subtitleDirectories': course.subtitleDirectories,
      'title': course.title,
      'description': course.description,
      'sourceLabel': course.sourceLabel,
      'spokenLanguage': course.spokenLanguage,
      'coverImage': course.coverImage,
      'level': course.level,
      'category': course.category,
      'progressPercent': course.progressPercent,
      'totalWords': course.totalWords,
      'completedEpisodes': course.completedEpisodes,
      'totalEpisodes': course.totalEpisodes,
      'lastStudiedStr': course.lastStudiedStr,
      'lastStudiedAtMs': course.lastStudiedAtMs,
      'rating': course.rating,
      'episodes': course.episodes
          .map(
            (LibraryEpisodeItem item) => <String, Object?>{
              'id': item.id,
              'numberStr': item.numberStr,
              'title': item.title,
              if (item.customTitle) 'customTitle': true,
              if (item.customCover) 'customCover': true,
              'durationMinutes': item.durationMinutes,
              'hasChineseSubtitles': item.hasChineseSubtitles,
              'hasEnglishSubtitles': item.hasEnglishSubtitles,
              'completed': item.completed,
              'progressPercent': item.progressPercent,
              'coverImage': item.coverImage,
              'lastWatchedStr': item.lastWatchedStr,
              'progressTimeStr': item.progressTimeStr,
              'totalTimeStr': item.totalTimeStr,
              'videoAsset': item.videoAsset,
              'sourceUrl': item.sourceUrl,
              'videoMissing': item.videoMissing,
              'enSubtitleAsset': item.enSubtitleAsset,
              'cnSubtitleAsset': item.cnSubtitleAsset,
              'subtitleTracks': item.subtitleTracks
                  .map(
                    (LibrarySubtitleTrackItem track) => <String, Object?>{
                      'languageCode': track.languageCode,
                      'languageLabel': track.languageLabel,
                      'path': track.path,
                    },
                  )
                  .toList(growable: false),
            },
          )
          .toList(growable: false),
    };
  }

  List<LibraryCourseData> _decodeCourses(String raw) {
    try {
      final List<Object?> parsed = jsonDecode(raw) as List<Object?>;
      return parsed
          .cast<Map<String, Object?>>()
          .map(_courseFromJson)
          .toList(growable: false);
    } catch (_) {
      return const <LibraryCourseData>[];
    }
  }

  LibraryCourseData _courseFromJson(Map<String, Object?> courseJson) {
    final List<LibraryEpisodeItem> episodes = _decodeEpisodes(
      courseId: courseJson['id']! as String,
      episodesJson: courseJson['episodes'] as List<Object?>?,
    );

    return LibraryCourseData(
      id: courseJson['id']! as String,
      videoDirectories:
          (courseJson['videoDirectories'] as List<Object?>? ??
                  const <Object?>[])
              .cast<String>(),
      subtitleDirectories:
          (courseJson['subtitleDirectories'] as List<Object?>? ??
                  const <Object?>[])
              .cast<String>(),
      title: courseJson['title']! as String,
      description: courseJson['description']! as String,
      sourceLabel: courseJson['sourceLabel'] as String? ?? '本地资源',
      spokenLanguage: courseJson['spokenLanguage'] as String? ?? '',
      coverImage: courseJson['coverImage']! as String,
      level: courseJson['level']! as String,
      category: courseJson['category']! as String,
      progressPercent: courseJson['progressPercent']! as int,
      totalWords: courseJson['totalWords']! as int,
      completedEpisodes: courseJson['completedEpisodes']! as int,
      totalEpisodes: episodes.length,
      lastStudiedStr: courseJson['lastStudiedStr']! as String,
      lastStudiedAtMs: (courseJson['lastStudiedAtMs'] as num?)?.toInt(),
      rating: (courseJson['rating'] as num?)?.toDouble() ?? 0.0,
      episodes: episodes,
    );
  }

  List<LibraryEpisodeItem> _decodeEpisodes({
    required String courseId,
    required List<Object?>? episodesJson,
  }) {
    if (episodesJson == null) {
      return const <LibraryEpisodeItem>[];
    }

    final Set<String> seenIds = <String>{};
    final List<Map<String, Object?>> items = episodesJson
        .cast<Map<String, Object?>>()
        .where(_shouldKeepStoredEpisode)
        .toList(growable: false);
    return <LibraryEpisodeItem>[
      for (int index = 0; index < items.length; index++)
        _decodeEpisodeItem(
          courseId: courseId,
          json: items[index],
          index: index,
          seenIds: seenIds,
        ),
    ];
  }

  LibraryEpisodeItem _decodeEpisodeItem({
    required String courseId,
    required Map<String, Object?> json,
    required int index,
    required Set<String> seenIds,
  }) {
    final String storedId = json['id'] as String? ?? '';
    final String resolvedId = storedId.isNotEmpty && seenIds.add(storedId)
        ? storedId
        : '$courseId-ep${(index + 1).toString().padLeft(2, '0')}';
    seenIds.add(resolvedId);

    return LibraryEpisodeItem(
      id: resolvedId,
      videoMissing: json['videoMissing'] as bool? ?? false,
      numberStr: json['numberStr']! as String,
      title: json['title']! as String,
      customTitle: json['customTitle'] == true,
      customCover: json['customCover'] == true,
      durationMinutes: json['durationMinutes']! as int,
      hasChineseSubtitles: json['hasChineseSubtitles']! as bool,
      hasEnglishSubtitles: json['hasEnglishSubtitles']! as bool,
      completed: json['completed']! as bool,
      progressPercent: json['progressPercent']! as int,
      coverImage: json['coverImage'] as String? ?? '',
      lastWatchedStr: json['lastWatchedStr'] as String?,
      progressTimeStr: json['progressTimeStr'] as String?,
      totalTimeStr: json['totalTimeStr'] as String?,
      videoAsset: _sanitizeStoredPath(json['videoAsset'] as String?),
      sourceUrl: (json['sourceUrl'] as String?)?.trim().isNotEmpty == true
          ? (json['sourceUrl'] as String).trim()
          : null,
      enSubtitleAsset: _sanitizeStoredPath(json['enSubtitleAsset'] as String?),
      cnSubtitleAsset: _sanitizeStoredPath(json['cnSubtitleAsset'] as String?),
      subtitleTracks:
          ((json['subtitleTracks'] as List<Object?>?) ?? const <Object?>[])
              .cast<Map<String, Object?>>()
              .where(
                (Map<String, Object?> track) => ImportMatcher.isImportablePath(
                  track['path'] as String? ?? '',
                ),
              )
              .map(
                (Map<String, Object?> track) => LibrarySubtitleTrackItem(
                  languageCode: track['languageCode']! as String,
                  languageLabel: track['languageLabel']! as String,
                  path: track['path']! as String,
                ),
              )
              .toList(growable: false),
    );
  }

  String _buildCourseId(String videoFolder, List<ImportMatchRow> rows) {
    final String prefix = videoFolder.isNotEmpty
        ? _slug(videoFolder.split(RegExp(r'[\\/]')).last.replaceAll('-', '_'))
        : rows.isNotEmpty
        ? _slug(_stripExtension(rows.first.videoFile))
        : 'imported_course';
    return rows.isNotEmpty && rows.first.videoFile.isNotEmpty
        ? '$prefix-${_slug(rows.first.videoFile)}'
        : 'imported_${DateTime.now().millisecondsSinceEpoch}';
  }

  String _buildCourseTitle(String videoFolder, List<ImportMatchRow> rows) {
    final List<String> segments = videoFolder
        .split(RegExp(r'[\\/]'))
        .where((String item) => item.trim().isNotEmpty)
        .toList(growable: false);
    if (segments.isNotEmpty && segments.last.trim().isNotEmpty) {
      return segments.last.trim();
    }
    if (rows.isNotEmpty) {
      return _stripExtension(rows.first.videoFile).trim();
    }
    return '已导入课程';
  }

  bool _shouldKeepStoredEpisode(Map<String, Object?> json) {
    if (json['customTitle'] == true || json['customCover'] == true) return true;
    final String videoPath = json['videoAsset'] as String? ?? '';
    if (!ImportMatcher.isImportablePath(videoPath)) {
      return false;
    }

    final List<String> subtitlePaths = <String>[
      json['enSubtitleAsset'] as String? ?? '',
      json['cnSubtitleAsset'] as String? ?? '',
      ...(((json['subtitleTracks'] as List<Object?>?) ?? const <Object?>[])
          .cast<Map<String, Object?>>()
          .map((Map<String, Object?> track) => track['path'] as String? ?? '')),
    ].where((String path) => path.trim().isNotEmpty).toList(growable: false);

    final bool containsVerifySubtitle = subtitlePaths.any(
      (String path) => !ImportMatcher.isImportablePath(path),
    );
    if (!containsVerifySubtitle) {
      return true;
    }

    final String normalizedVideoName = videoPath
        .replaceAll(r'\', '/')
        .split('/')
        .last
        .toLowerCase();
    final String normalizedTitle = (json['title'] as String? ?? '')
        .trim()
        .toLowerCase();
    return !normalizedVideoName.startsWith('lesson') &&
        !normalizedTitle.startsWith('lesson');
  }

  String? _sanitizeStoredPath(String? path) {
    if (path == null || path.trim().isEmpty) {
      return path;
    }
    return ImportMatcher.isImportablePath(path) ? path : null;
  }

  LibraryEpisodeItem? _findMatchingEpisode(
    List<LibraryEpisodeItem> previous,
    LibraryEpisodeItem next,
  ) {
    for (final LibraryEpisodeItem item in previous) {
      if (item.id == next.id) {
        return item;
      }
    }
    final String? nextKey = _episodeMediaKey(next);
    if (nextKey == null || nextKey.isEmpty) {
      return null;
    }
    for (final LibraryEpisodeItem item in previous) {
      final String? key = _episodeMediaKey(item);
      if (key != null && key == nextKey) {
        return item;
      }
    }
    return null;
  }

  String? _episodeMediaKey(LibraryEpisodeItem episode) {
    for (final String? candidate in <String?>[
      episode.sourceUrl,
      episode.videoAsset,
    ]) {
      if (candidate == null || candidate.trim().isEmpty) {
        continue;
      }
      final String? fromPath = bilibiliIdKeyFromPath(candidate);
      if (fromPath != null && fromPath.isNotEmpty) {
        return fromPath.toUpperCase();
      }
      final Map<String, String>? ids = BilibiliImport.extractIds(candidate);
      final String? bvid = ids?['bvid']?.trim();
      if (bvid != null && bvid.isNotEmpty) {
        return bvid.toUpperCase();
      }
      final String? aid = ids?['aid']?.trim();
      if (aid != null && aid.isNotEmpty) {
        return 'AV$aid';
      }
    }
    return null;
  }

  /// Re-import / expand must keep user-renamed titles and custom covers.
  LibraryCourseData _mergeImportedCourse({
    required LibraryCourseData previous,
    required LibraryCourseData incoming,
  }) {
    final List<LibraryEpisodeItem> episodes = <LibraryEpisodeItem>[
      for (final LibraryEpisodeItem episode in incoming.episodes)
        _mergeImportedEpisode(
          next: episode,
          previous: _findMatchingEpisode(previous.episodes, episode),
        ),
    ];
    final bool keepCustomTitle = previous.episodes.any(
          (LibraryEpisodeItem e) => e.customTitle,
        ) ||
        episodes.any((LibraryEpisodeItem e) => e.customTitle) ||
        (!looksLikeInternalLibraryId(previous.title) &&
            looksLikeInternalLibraryId(incoming.title));
    final bool keepCustomCover = previous.episodes.any(
          (LibraryEpisodeItem e) => e.customCover,
        ) ||
        episodes.any((LibraryEpisodeItem e) => e.customCover);
    // Prefer previous human title over raw bilibili-season ids from re-import.
    final String? preservedTitle = keepCustomTitle
        ? libraryCourseDisplayTitle(
            previous.copyWith(episodes: episodes.isEmpty ? previous.episodes : episodes),
          )
        : (looksLikeInternalLibraryId(incoming.title)
            ? libraryCourseDisplayTitle(
                incoming.copyWith(
                  title: previous.title,
                  episodes: episodes,
                ),
              )
            : null);
    final String? preservedCover = keepCustomCover
        ? (previous.episodes.length == 1 && previous.episodes.single.customCover
            ? previous.coverImage
            : (episodes.length == 1 && episodes.single.customCover
                ? episodes.single.coverImage
                : previous.coverImage))
        : null;
    return incoming.copyWith(
      title: preservedTitle,
      coverImage: preservedCover,
      progressPercent: previous.progressPercent,
      completedEpisodes: previous.completedEpisodes,
      lastStudiedStr: previous.lastStudiedStr,
      lastStudiedAtMs: previous.lastStudiedAtMs,
      episodes: episodes,
    );
  }

  /// Keep progress + already-downloaded local MP4/subs when a re-import only
  /// refreshed the current episode (other 合集分集 would otherwise revert to
  /// watch URLs and re-download on open).
  LibraryEpisodeItem _mergeImportedEpisode({
    required LibraryEpisodeItem next,
    required LibraryEpisodeItem? previous,
  }) {
    if (previous == null) {
      return next;
    }
    final bool nextHasVideo = isUsableLocalVideoPath(next.videoAsset);
    final bool prevHasVideo = isUsableLocalVideoPath(previous.videoAsset);
    final bool nextHasEn = isUsableSubtitlePath(next.enSubtitleAsset);
    final bool prevHasEn = isUsableSubtitlePath(previous.enSubtitleAsset);
    final bool nextHasZh = isUsableSubtitlePath(next.cnSubtitleAsset);
    final bool prevHasZh = isUsableSubtitlePath(previous.cnSubtitleAsset);
    final String? mergedVideo = nextHasVideo
        ? next.videoAsset
        : (prevHasVideo ? previous.videoAsset : next.videoAsset);
    final String? mergedSource =
        (next.sourceUrl ?? '').trim().isNotEmpty
        ? next.sourceUrl
        : previous.sourceUrl;
    // Never keep previous CC when the durable source BV/page changed — that
    // reintroduced 合集/分P 串台 after re-import/expand.
    final String? nextSourceKey = bilibiliEpisodeCacheKey(
      sourceUrl: mergedSource,
      episode: next,
    );
    final String? prevEnKey = bilibiliIdKeyFromPath(previous.enSubtitleAsset);
    final String? prevZhKey = bilibiliIdKeyFromPath(previous.cnSubtitleAsset);
    // Non-Bilibili remote softsubs (OSS oss-redirect) have no BV key — keep them.
    bool keepPrevRemoteSoftsub(String? path) {
      if (!isRemoteSubtitlePath(path)) {
        return false;
      }
      final String p = path!.trim();
      return !p.contains('/bilibili/') &&
          !p.contains(r'\bilibili\') &&
          !p.contains(
            '${Platform.pathSeparator}bilibili${Platform.pathSeparator}',
          );
    }

    final bool prevEnAligned = bilibiliMediaKeysAligned(prevEnKey, nextSourceKey) ||
        keepPrevRemoteSoftsub(previous.enSubtitleAsset);
    final bool prevZhAligned = bilibiliMediaKeysAligned(prevZhKey, nextSourceKey) ||
        keepPrevRemoteSoftsub(previous.cnSubtitleAsset);
    final String? mergedEn = nextHasEn
        ? next.enSubtitleAsset
        : (prevHasEn && prevEnAligned
              ? previous.enSubtitleAsset
              : next.enSubtitleAsset);
    final String? mergedZh = nextHasZh
        ? next.cnSubtitleAsset
        : (prevHasZh && prevZhAligned
              ? previous.cnSubtitleAsset
              : next.cnSubtitleAsset);
    final bool hasLocalVideo = isUsableLocalVideoPath(mergedVideo);
    return next.copyWith(
      title: previous.customTitle ? previous.title : null,
      customTitle: previous.customTitle,
      customCover: previous.customCover,
      completed: previous.completed,
      progressPercent: previous.progressPercent,
      lastWatchedStr: previous.lastWatchedStr,
      progressTimeStr: previous.progressTimeStr,
      totalTimeStr: previous.totalTimeStr,
      videoAsset: mergedVideo,
      sourceUrl: mergedSource,
      videoMissing: hasLocalVideo ? false : next.videoMissing,
      enSubtitleAsset: mergedEn,
      cnSubtitleAsset: mergedZh,
      hasEnglishSubtitles: isUsableSubtitlePath(mergedEn),
      hasChineseSubtitles: isUsableSubtitlePath(mergedZh),
      subtitleTracks: next.subtitleTracks.isNotEmpty
          ? next.subtitleTracks
          : previous.subtitleTracks,
      coverImage: !previous.customCover && next.coverImage.trim().isNotEmpty
          ? next.coverImage
          : previous.coverImage,
    );
  }

  String _buildEpisodeId(
    String courseId,
    ImportMatchRow row,
    int index,
    Set<String> occupiedIds,
  ) {
    int episodeNumber = index + 1;
    String id;
    do {
      id = '$courseId-ep${(episodeNumber++).toString().padLeft(2, '0')}';
    } while (!occupiedIds.add(id));
    return id;
  }

  LibraryEpisodeItem _buildEpisodeItem(
    ImportMatchRow row, {
    required String courseId,
    required String episodeId,
    required String coverImage,
  }) {
    final String number = _extractEpisodeNumber(
      row.episodeName,
    ).toString().padLeft(2, '0');
    return LibraryEpisodeItem(
      subtitleTracks: row.subtitleTracks.values
          .map(
            (ImportSubtitleTrack track) => LibrarySubtitleTrackItem(
              languageCode: track.languageCode,
              languageLabel: track.languageLabel,
              path: track.path,
            ),
          )
          .toList(growable: false),
      id: episodeId,
      numberStr: number,
      title: row.episodeName,
      durationMinutes: 30,
      hasChineseSubtitles: row.hasChinese,
      hasEnglishSubtitles: row.hasEnglish,
      completed: false,
      progressPercent: 0,
      coverImage: coverImage,
      videoAsset: row.videoPath,
      enSubtitleAsset: row.englishSubtitlePath,
      cnSubtitleAsset: row.chineseSubtitlePath,
    );
  }

  int _extractEpisodeNumber(String name) {
    final RegExp matcher = RegExp(r'(\d+)');
    final Match? match = matcher.firstMatch(name);
    if (match == null) {
      return 0;
    }
    return int.tryParse(match.group(1) ?? '0') ?? 0;
  }

  String _stripExtension(String value) {
    final int index = value.lastIndexOf('.');
    if (index <= 0) {
      return value;
    }
    return value.substring(0, index);
  }

  String _slug(String value) {
    return value
        .toLowerCase()
        .trim()
        .replaceAll(RegExp('[^a-z0-9]+'), '_')
        .replaceAll(RegExp('_+'), '_')
        .replaceAll(RegExp(r'^_|_\$'), '');
  }

  Future<void> _deleteManagedImportDirectories(
    List<LibraryCourseData> courses,
  ) async {
    final Set<String> directories = <String>{};
    for (final LibraryCourseData course in courses) {
      for (final LibraryEpisodeItem episode in course.episodes) {
        for (final String? path in <String?>[
          episode.videoAsset,
          episode.enSubtitleAsset,
          episode.cnSubtitleAsset,
          ...episode.subtitleTracks.map(
            (LibrarySubtitleTrackItem item) => item.path,
          ),
        ]) {
          final String? managedDirectory = _managedImportDirectoryForPath(path);
          if (managedDirectory != null) {
            directories.add(managedDirectory);
          }
        }
      }
    }

    final List<String> sortedDirectories = directories.toList(growable: false)
      ..sort((String a, String b) => b.length.compareTo(a.length));
    for (final String directoryPath in sortedDirectories) {
      final Directory directory = Directory(directoryPath);
      if (!directory.existsSync()) {
        continue;
      }
      try {
        await directory.delete(recursive: true);
      } catch (_) {
        // ponytail: best-effort cleanup; stale files are less bad than blocked deletion.
      }
    }
  }

  String? _managedImportDirectoryForPath(String? rawPath) {
    if (rawPath == null || rawPath.trim().isEmpty) {
      return null;
    }
    final String normalized = rawPath.replaceAll(r'\', '/');
    const String marker = '/imported_sources/';
    final int markerIndex = normalized.indexOf(marker);
    if (markerIndex < 0) {
      return null;
    }

    final String prefix = normalized.substring(0, markerIndex + marker.length);
    final List<String> segments = normalized
        .substring(markerIndex + marker.length)
        .split('/')
        .where((String segment) => segment.isNotEmpty)
        .toList(growable: false);
    if (segments.isEmpty) {
      return null;
    }

    final List<String> managedSegments =
        segments.first == 'confirmed_imports' && segments.length >= 2
        ? <String>['confirmed_imports', segments[1]]
        : <String>[segments.first];
    return '$prefix${managedSegments.join('/')}';
  }
}

bool _isLocalSoftsubFile(String? path) {
  final String value = (path ?? '').trim();
  if (value.isEmpty) {
    return false;
  }
  if (value.startsWith('http://') ||
      value.startsWith('https://') ||
      value.startsWith('/api/') ||
      value.startsWith('/media/')) {
    return false;
  }
  try {
    final File file = File(value);
    return file.existsSync() && file.lengthSync() > 16;
  } catch (_) {
    return false;
  }
}

final RegExp _importIdAssetRe = RegExp(
  r'/api/(?:imports|netdisk/play)/(\d+)',
  caseSensitive: false,
);

int? _importIdFromEpisodeAssets(LibraryEpisodeItem episode) {
  for (final String? raw in <String?>[
    episode.videoAsset,
    episode.sourceUrl,
    episode.enSubtitleAsset,
    episode.cnSubtitleAsset,
  ]) {
    final String value = (raw ?? '').trim();
    if (value.isEmpty) continue;
    final Match? m = _importIdAssetRe.firstMatch(value);
    if (m != null) {
      final int? id = int.tryParse(m.group(1)!);
      if (id != null) return id;
    }
  }
  return null;
}

/// Prefer on-disk softsubs / netdisk_media videos after catalog sync.
LibraryCourseData _preserveLocalSoftsubPaths(
  LibraryCourseData cloud,
  LibraryCourseData? previous,
) {
  if (previous == null || previous.episodes.isEmpty) {
    return cloud;
  }
  final Map<String, LibraryEpisodeItem> prevById = <String, LibraryEpisodeItem>{
    for (final LibraryEpisodeItem e in previous.episodes) e.id: e,
  };
  // public-series-* episode ids differ from netdisk-series-*; match by import id.
  final Map<int, LibraryEpisodeItem> prevByImportId =
      <int, LibraryEpisodeItem>{};
  for (final LibraryEpisodeItem e in previous.episodes) {
    final int? id = _importIdFromEpisodeAssets(e);
    if (id != null && isUsableLocalVideoPath(e.videoAsset)) {
      prevByImportId.putIfAbsent(id, () => e);
    }
  }
  final List<LibraryEpisodeItem> episodes = cloud.episodes.map((
    LibraryEpisodeItem ep,
  ) {
    LibraryEpisodeItem? prev = prevById[ep.id];
    if (prev == null) {
      final int? id = _importIdFromEpisodeAssets(ep);
      if (id != null) {
        prev = prevByImportId[id];
      }
    }
    if (prev == null) {
      return ep;
    }
    final String? en = _isLocalSoftsubFile(prev.enSubtitleAsset)
        ? prev.enSubtitleAsset
        : ep.enSubtitleAsset;
    final String? zh = _isLocalSoftsubFile(prev.cnSubtitleAsset)
        ? prev.cnSubtitleAsset
        : ep.cnSubtitleAsset;
    final String? video = isUsableLocalVideoPath(prev.videoAsset)
        ? prev.videoAsset
        : ep.videoAsset;
    if (en == ep.enSubtitleAsset &&
        zh == ep.cnSubtitleAsset &&
        video == ep.videoAsset) {
      return ep;
    }
    return ep.copyWith(
      enSubtitleAsset: en,
      cnSubtitleAsset: zh,
      videoAsset: video,
      hasEnglishSubtitles:
          (en != null && en.trim().isNotEmpty) || ep.hasEnglishSubtitles,
      hasChineseSubtitles:
          (zh != null && zh.trim().isNotEmpty) || ep.hasChineseSubtitles,
      videoMissing: video == null || video.trim().isEmpty
          ? ep.videoMissing
          : false,
    );
  }).toList(growable: false);
  return cloud.copyWith(episodes: episodes);
}
