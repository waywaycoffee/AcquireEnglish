import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../authentication/presentation/account_storage.dart';
import '../../drama/domain/drama_catalog.dart';
import '../../library/presentation/library_catalog_provider.dart';
import '../../library/presentation/library_mock_data.dart';
import '../../membership/domain/free_trial_seeds.dart';
import '../../onboarding/domain/onboarding_profile.dart';
import '../../onboarding/presentation/onboarding_provider.dart';
import '../../sync/data/acquire_api_client.dart';
import '../../sync/presentation/daily_feed_provider.dart';
import '../data/today_journey_store.dart';
import 'today_plan_materials.dart';

/// Curated cold-start picks (watch URL + preferred OSS/drama cover).
class _SeedPick {
  const _SeedPick({
    required this.title,
    required this.watchUrl,
    required this.bvid,
    this.coverUrl = '',
    this.durationMinutes = 8,
  });

  final String title;
  final String watchUrl;
  final String bvid;
  final String coverUrl;
  final int durationMinutes;
}

/// Level × learner-stage defaults that already exist as free-trial / matrix
/// candidates, with OSS drama covers when we have them.
_SeedPick _fallbackPick({
  required String level,
  required String? ageBandId,
}) {
  final String stage = normalizeLearnerStageId(ageBandId) ?? 'student';
  final String band = level.trim().toUpperCase();
  final bool beginner = band.contains('零') ||
      band.startsWith('A1') ||
      band == 'ZERO' ||
      band.isEmpty;

  if (stage == 'child' || (stage == 'student' && beginner)) {
    return const _SeedPick(
      title: 'SciShow Kids · 入门磨耳朵',
      watchUrl: 'https://www.bilibili.com/video/BV1RAxrzQEuA',
      bvid: 'BV1RAxrzQEuA',
      durationMinutes: 6,
    );
  }
  if (stage == 'adult') {
    return const _SeedPick(
      title: '摩登家庭 · 日常对话',
      watchUrl: 'https://www.bilibili.com/video/BV1phynYEEBx',
      bvid: 'BV1phynYEEBx',
      coverUrl: '/media/misc/drama-covers/modern-family.jpg',
      durationMinutes: 10,
    );
  }
  // Student default: Friends with OSS cover.
  return const _SeedPick(
    title: '老友记影子跟读',
    watchUrl: 'https://www.bilibili.com/video/BV1phynYEEBx',
    bvid: 'BV1phynYEEBx',
    coverUrl: '/media/misc/drama-covers/friends.jpg',
    durationMinutes: 10,
  );
}

bool _bvidMatch(String haystack, String bvid) {
  final String bv = bvid.trim().toUpperCase();
  if (bv.isEmpty) return false;
  return haystack.toUpperCase().contains(bv);
}

({LibraryCourseData course, LibraryEpisodeItem episode})? _findCatalogHit(
  List<LibraryCourseData> courses,
  String bvid,
) {
  for (final LibraryCourseData course in courses) {
    for (final LibraryEpisodeItem episode in course.episodes) {
      if (episode.videoMissing) continue;
      final String blob =
          '${course.id} ${course.title} ${episode.id} ${episode.title} ${episode.videoAsset ?? ''}';
      if (_bvidMatch(blob, bvid)) {
        return (course: course, episode: episode);
      }
    }
  }
  return null;
}

String _coverForCourse(LibraryCourseData course, LibraryEpisodeItem episode) {
  final String ep = episode.coverImage.trim();
  if (ep.isNotEmpty) return ep;
  final String courseCover = course.coverImage.trim();
  if (courseCover.isNotEmpty) return courseCover;
  final DramaCatalogEntry? drama = catalogEntryForCourse(course);
  return (drama?.coverUrl ?? '').trim();
}

JourneyActivity _activityFromPick(_SeedPick pick, {String? coverUrl}) {
  final String cover = (coverUrl ?? pick.coverUrl).trim();
  return journeyActivity(
    route: libraryWatchPlanRoute(pick.watchUrl, coverUrl: cover),
    title: pick.title,
    durationMinutes: pick.durationMinutes,
  );
}

/// When today has no video yet, seed one playable pick from catalog / feed /
/// curated OSS-cover defaults using ability level + age stage.
Future<bool> seedDefaultTodayVideoIfEmpty(
  WidgetRef ref,
  TodayJourneyStore store,
) async {
  if (store.selectedMaterials(TodayStudyTrack.video).isNotEmpty) {
    return false;
  }

  final OnboardingProfile profile = ref.read(onboardingProvider);
  final AcquirePreferencesDto prefs = ref.read(learningPreferencesProvider);
  final String level = profile.abilityId == null
      ? (prefs.level.trim().isEmpty ? profile.resolvedLevel : prefs.level)
      : profile.resolvedLevel;
  final String? ageBandId = profile.ageBandId ??
      prefs.tags
          .where((String t) => t.startsWith(kAgeTagPrefix))
          .map((String t) => t.substring(kAgeTagPrefix.length))
          .firstOrNull;

  final List<LibraryCourseData> courses = ref.read(libraryCatalogProvider);
  final List<AcquireDailyFeedItemDto> feed = ref.read(dailyFeedProvider);
  final _SeedPick fallback = _fallbackPick(level: level, ageBandId: ageBandId);

  // 1) Imported / free-trial catalog hit for the curated bvid.
  final hit = _findCatalogHit(courses, fallback.bvid);
  if (hit != null) {
    final String cover = _coverForCourse(hit.course, hit.episode);
    final String watch = hit.episode.videoAsset?.startsWith('http') == true
        ? hit.episode.videoAsset!.trim()
        : fallback.watchUrl;
    await store.saveSelectedMaterials(
      TodayStudyTrack.video,
      <JourneyActivity>[
        journeyActivity(
          route: libraryWatchPlanRoute(
            watch.isEmpty ? fallback.watchUrl : watch,
            coverUrl: cover.isNotEmpty ? cover : fallback.coverUrl,
          ),
          title: hit.episode.title.trim().isNotEmpty
              ? hit.episode.title.trim()
              : hit.course.title,
          durationMinutes: hit.episode.durationMinutes > 0
              ? hit.episode.durationMinutes
              : fallback.durationMinutes,
        ),
      ],
    );
    return true;
  }

  // 2) Any free-trial seed already in catalog (prefer English seed titles).
  for (final FreeTrialSeedItem seed in freeTrialSeedsFor('video')) {
    if (seed.bvid.isEmpty) continue;
    final seedHit = _findCatalogHit(courses, seed.bvid);
    if (seedHit == null) continue;
    final String cover = _coverForCourse(seedHit.course, seedHit.episode);
    await store.saveSelectedMaterials(
      TodayStudyTrack.video,
      <JourneyActivity>[
        journeyActivity(
          route: libraryWatchPlanRoute(
            seed.watchUrl.isNotEmpty ? seed.watchUrl : fallback.watchUrl,
            coverUrl: cover.isNotEmpty ? cover : fallback.coverUrl,
          ),
          title: seed.title,
          durationMinutes: seedHit.episode.durationMinutes > 0
              ? seedHit.episode.durationMinutes
              : fallback.durationMinutes,
        ),
      ],
    );
    return true;
  }

  // 3) Daily feed item closest to level (cover already remote).
  for (final AcquireDailyFeedItemDto item in feed) {
    final String watch = item.watchUrl.trim();
    if (watch.isEmpty) continue;
    final String cover = (item.coverUrl ?? '').trim();
    await store.saveSelectedMaterials(
      TodayStudyTrack.video,
      <JourneyActivity>[
        journeyActivity(
          route: libraryWatchPlanRoute(watch, coverUrl: cover),
          title: item.title.trim().isEmpty ? fallback.title : item.title.trim(),
          durationMinutes: fallback.durationMinutes,
        ),
      ],
    );
    return true;
  }

  // 4) Curated fallback with OSS cover when available — opens via watchUrl.
  await store.saveSelectedMaterials(
    TodayStudyTrack.video,
    <JourneyActivity>[_activityFromPick(fallback)],
  );
  return true;
}

/// Convenience for callers that only have an account id.
Future<bool> seedDefaultTodayVideoForAccount(WidgetRef ref) async {
  final String account = ref.read(studyAccountProvider);
  final TodayJourneyStore store = TodayJourneyStore(account, DateTime.now());
  return seedDefaultTodayVideoIfEmpty(ref, store);
}
