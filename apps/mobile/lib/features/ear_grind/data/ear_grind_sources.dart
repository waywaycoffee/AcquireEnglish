import 'dart:io';

import '../../daily_path/data/oral_core_library_mapper.dart';
import '../../daily_path/domain/oral_core_series.dart';
import '../../home/presentation/learning_dashboard_provider.dart';
import '../../import_course/data/bilibili_episode_prepare.dart';
import '../../import_course/data/netdisk_local_download.dart';
import '../../learning_modules/official_skill_course_media.dart';
import '../../library/presentation/library_mock_data.dart';
import '../../player/presentation/player_ecs_stream.dart';
import '../../player/presentation/player_media_source.dart';
import '../../reading/domain/reading_doc.dart';
import '../../reading/presentation/content_media_provider.dart';
import '../../reading/presentation/reading_library_provider.dart';
import '../../words/domain/foundation_media.dart';
import 'ear_grind_controller.dart';

/// One row in 磨耳朵 hub sections (instant-play oriented).
class EarGrindPlayableItem {
  const EarGrindPlayableItem({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.mediaPath,
    required this.section,
    this.isVideo = true,
    this.course,
    this.episode,
    this.needsEcsResolve = false,
  });

  final String id;
  final String title;
  final String subtitle;

  /// Relative `/media/...`, absolute https, or local file path.
  final String mediaPath;
  final EarGrindHubSection section;
  final bool isVideo;
  final LibraryCourseData? course;
  final LibraryEpisodeItem? episode;

  /// Watched library rows that still need [tryResolveEcsCourseVideoStream].
  final bool needsEcsResolve;
}

enum EarGrindHubSection {
  oralCore,
  watched,
  reading,
  library,
}

/// True when [raw] already points at ECS/OSS `/media/...` or a local file.
bool earGrindLooksInstantPlayable(String? raw) {
  final String value = (raw ?? '').trim();
  if (value.isEmpty) {
    return false;
  }
  if (OfficialSkillCourseMedia.looksLikeEcsMediaPath(value)) {
    return true;
  }
  if ((value.startsWith('http://') || value.startsWith('https://')) &&
      value.contains('/media/')) {
    return true;
  }
  if (isUsableLocalVideoPath(value)) {
    return true;
  }
  // Local audio (not covered by isUsableLocalVideoPath).
  if (!value.startsWith('http://') &&
      !value.startsWith('https://') &&
      !value.startsWith('/media/') &&
      looksLikeAudioPath(value)) {
    try {
      final File file = File(value);
      return file.existsSync() && file.lengthSync() > 1024;
    } catch (_) {
      return false;
    }
  }
  return false;
}

String earGrindAbsolutePlayUrl(String raw) {
  final String value = raw.trim();
  if (value.isEmpty) {
    return value;
  }
  if (OfficialSkillCourseMedia.looksLikeEcsMediaPath(value) ||
      value.startsWith('/media/')) {
    return OfficialSkillCourseMedia.absoluteMediaUrl(value);
  }
  return createPlayerMediaUri(value);
}

/// 片库可听: ECS/OSS or local cache only — never netdisk drama as primary grind.
List<EarGrindPlayableItem> buildEarGrindLibraryInstantItems(
  List<LibraryCourseData> courses, {
  int limit = 40,
}) {
  final List<EarGrindPlayableItem> out = <EarGrindPlayableItem>[];
  for (final LibraryCourseData course in courses) {
    if (isNetdiskCourse(course)) {
      continue;
    }
    if (OfficialSkillCourseMedia.isOfficialSkillSeries(course.id)) {
      // Official skill series (oral_core etc.) have dedicated sections.
      continue;
    }
    for (final LibraryEpisodeItem ep in course.episodes) {
      if (ep.videoMissing) {
        continue;
      }
      final String asset = (ep.videoAsset ?? '').trim();
      if (!earGrindLooksInstantPlayable(asset)) {
        continue;
      }
      out.add(
        EarGrindPlayableItem(
          id: ep.id,
          title: ep.title,
          subtitle: course.title,
          mediaPath: asset,
          section: EarGrindHubSection.library,
          isVideo: looksLikeVideoPath(asset) ||
              !looksLikeAudioPath(asset),
          course: course,
          episode: ep,
        ),
      );
      if (out.length >= limit) {
        return out;
      }
    }
  }
  return out;
}

Set<String> collectWatchedVideoKeys(LearningActivityState activity) {
  final Set<String> keys = <String>{
    ...activity.today.watchedVideoKeys,
    for (final LearningDailyRecord record in activity.records.values)
      ...record.watchedVideoKeys,
  };
  return keys;
}

/// 我看过的: Bilibili / YouTube / library episodes the user already watched.
List<EarGrindPlayableItem> buildEarGrindWatchedItems({
  required Set<String> watchedKeys,
  required List<LibraryCourseData> courses,
  String? lastEpisodeId,
  int limit = 30,
}) {
  final Map<String, (LibraryCourseData, LibraryEpisodeItem)> byId =
      <String, (LibraryCourseData, LibraryEpisodeItem)>{};
  for (final LibraryCourseData course in courses) {
    for (final LibraryEpisodeItem ep in course.episodes) {
      byId[ep.id] = (course, ep);
    }
  }

  final List<String> ordered = <String>[];
  void addKey(String? key) {
    final String id = (key ?? '').trim();
    if (id.isEmpty || ordered.contains(id)) {
      return;
    }
    ordered.add(id);
  }

  addKey(lastEpisodeId);
  watchedKeys.forEach(addKey);
  // Progress-touched episodes count as “watched” even without daily keys.
  for (final LibraryCourseData course in courses) {
    if (isNetdiskCourse(course)) {
      continue;
    }
    for (final LibraryEpisodeItem ep in course.episodes) {
      if (ep.progressPercent > 0 || ep.completed) {
        addKey(ep.id);
      }
    }
  }

  final List<EarGrindPlayableItem> out = <EarGrindPlayableItem>[];
  for (final String id in ordered) {
    final (LibraryCourseData, LibraryEpisodeItem)? hit = byId[id];
    if (hit == null) {
      continue;
    }
    final LibraryCourseData course = hit.$1;
    final LibraryEpisodeItem ep = hit.$2;
    if (isNetdiskCourse(course) &&
        !earGrindLooksInstantPlayable(ep.videoAsset)) {
      // Skip pure 网盘美剧 streams without ECS/local cache.
      continue;
    }
    final String asset = (ep.videoAsset ?? '').trim();
    final bool instant = earGrindLooksInstantPlayable(asset);
    out.add(
      EarGrindPlayableItem(
        id: ep.id,
        title: ep.title,
        subtitle: course.title,
        mediaPath: asset,
        section: EarGrindHubSection.watched,
        course: course,
        episode: ep,
        needsEcsResolve: !instant,
      ),
    );
    if (out.length >= limit) {
      break;
    }
  }
  return out;
}

/// 我读过的: docs with progress that resolve to `/media/reading/...` audio/video.
List<EarGrindPlayableItem> buildEarGrindReadingItems({
  required ReadingLibraryState library,
  required FoundationMediaManifest manifest,
  int limit = 30,
}) {
  final List<ReadingProgress> progressed = library.progress.values.toList()
    ..sort((ReadingProgress a, ReadingProgress b) {
      final DateTime at = a.lastOpenedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final DateTime bt = b.lastOpenedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      return bt.compareTo(at);
    });

  final List<EarGrindPlayableItem> out = <EarGrindPlayableItem>[];
  final Set<String> seen = <String>{};
  for (final ReadingProgress p in progressed) {
    if (p.percent <= 0 && !p.completed && p.lastOpenedAt == null) {
      continue;
    }
    final ReadingDoc? doc = library.docById(p.docId);
    if (doc == null || seen.contains(doc.id)) {
      continue;
    }
    final FoundationMediaItem? media = readingMediaForDoc(manifest, doc.id) ??
        readingMediaForDoc(manifest, doc.title) ??
        readingMediaForDoc(manifest, doc.sourceLabel);
    if (media == null) {
      continue;
    }
    final String? audio = media.audioUrl?.trim();
    final String? video = media.videoUrl?.trim();
    final String? path = (audio != null && audio.isNotEmpty)
        ? audio
        : ((video != null && video.isNotEmpty) ? video : null);
    if (path == null || path.isEmpty) {
      continue;
    }
    if (!earGrindLooksInstantPlayable(path) &&
        !(path.startsWith('http://') || path.startsWith('https://'))) {
      continue;
    }
    seen.add(doc.id);
    final bool isVideo = video != null &&
        video.isNotEmpty &&
        (audio == null || audio.isEmpty);
    out.add(
      EarGrindPlayableItem(
        id: 'reading:${doc.id}',
        title: doc.displayTitle,
        subtitle: doc.sourceLabel.isNotEmpty
            ? doc.sourceLabel
            : (isVideo ? '有声视频' : '有声朗读'),
        mediaPath: path,
        section: EarGrindHubSection.reading,
        isVideo: isVideo,
      ),
    );
    if (out.length >= limit) {
      break;
    }
  }
  return out;
}

/// 短句磨耳朵: oral_core_9000 ECS videos.
List<EarGrindPlayableItem> buildEarGrindOralCoreItems({
  required List<LibraryCourseData> courses,
  OralCoreSeries? series,
  int limit = 24,
}) {
  LibraryCourseData? course;
  for (final LibraryCourseData c in courses) {
    if (c.id == OralCoreSeries.kSeriesId) {
      course = c;
      break;
    }
  }
  course ??= series == null ? null : oralCoreSeriesToLibraryCourse(series);
  if (course == null) {
    return const <EarGrindPlayableItem>[];
  }

  final List<EarGrindPlayableItem> out = <EarGrindPlayableItem>[];
  for (final LibraryEpisodeItem ep in course.episodes) {
    final String asset = (ep.videoAsset ?? '').trim().isNotEmpty
        ? ep.videoAsset!.trim()
        : OfficialSkillCourseMedia.relativeVideoPath(
            OralCoreSeries.kSeriesId,
            int.tryParse(ep.numberStr) ?? 0,
          );
    if (asset.isEmpty || asset.endsWith('/00/video.mp4')) {
      continue;
    }
    out.add(
      EarGrindPlayableItem(
        id: ep.id,
        title: ep.title,
        subtitle: course.title,
        mediaPath: asset,
        section: EarGrindHubSection.oralCore,
        course: course,
        episode: ep,
      ),
    );
    if (out.length >= limit) {
      break;
    }
  }
  return out;
}

/// Resolve a playable absolute URL for grind, preferring ECS/OSS cache.
///
/// Returns null when nothing is cached yet (caller should show a soft gap).
Future<String?> resolveEarGrindPlayUrl(EarGrindPlayableItem item) async {
  final LibraryCourseData? course = item.course;
  final LibraryEpisodeItem? episode = item.episode;

  if (course != null && episode != null) {
    final String? ecs = await tryResolveEcsCourseVideoStream(
      course: course,
      episode: episode,
      currentSource: item.mediaPath,
    );
    if (ecs != null && ecs.isNotEmpty) {
      return ecs;
    }
  }

  final String raw = item.mediaPath.trim();
  if (raw.isEmpty) {
    return null;
  }

  if (earGrindLooksInstantPlayable(raw) ||
      raw.startsWith('http://') ||
      raw.startsWith('https://')) {
    final String absolute = earGrindAbsolutePlayUrl(raw);
    if (absolute.startsWith('http://') || absolute.startsWith('https://')) {
      if (absolute.contains('/media/') ||
          OfficialSkillCourseMedia.looksLikeEcsMediaPath(raw)) {
        if (!await playerRemoteMediaExists(absolute)) {
          return null;
        }
      }
      return absolute;
    }
    return absolute;
  }

  return null;
}
