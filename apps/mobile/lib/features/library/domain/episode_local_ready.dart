import '../../import_course/data/bilibili_episode_prepare.dart';
import '../../subtitle_completion/spoken_language.dart';
import '../presentation/library_mock_data.dart';

bool _trackLooksEnglish(LibrarySubtitleTrackItem track) {
  final String code = track.languageCode.toLowerCase();
  return code == 'en' ||
      code == 'eng' ||
      code.startsWith('en-') ||
      code.contains('english');
}

bool _trackLooksChinese(LibrarySubtitleTrackItem track) {
  final String code = track.languageCode.toLowerCase();
  return code == 'zh' ||
      code == 'chi' ||
      code == 'zho' ||
      code == 'chs' ||
      code == 'cht' ||
      code.startsWith('zh-') ||
      code.contains('chinese') ||
      code.contains('中文');
}

bool _hasUsableEnglishSoftsubPath(LibraryEpisodeItem episode) {
  if (isUsableSubtitlePath(episode.enSubtitleAsset)) return true;
  for (final LibrarySubtitleTrackItem track in episode.subtitleTracks) {
    if (_trackLooksEnglish(track) && isUsableSubtitlePath(track.path)) {
      return true;
    }
  }
  return false;
}

bool _hasUsableChineseSoftsubPath(LibraryEpisodeItem episode) {
  if (isUsableSubtitlePath(episode.cnSubtitleAsset)) return true;
  for (final LibrarySubtitleTrackItem track in episode.subtitleTracks) {
    if (_trackLooksChinese(track) && isUsableSubtitlePath(track.path)) {
      return true;
    }
  }
  return false;
}

/// True when the episode already has study-ready English softsubs.
///
/// Accepts the catalog flag **or** a real EN path (legacy player/ASR callers).
bool episodeHasEnglishStudySubtitles(LibraryEpisodeItem episode) {
  if (episode.hasEnglishSubtitles) return true;
  return _hasUsableEnglishSoftsubPath(episode);
}

/// True when the episode already has study-ready Chinese softsubs.
bool episodeHasChineseStudySubtitles(LibraryEpisodeItem episode) {
  if (episode.hasChineseSubtitles) return true;
  return _hasUsableChineseSoftsubPath(episode);
}

/// True when English softsubs are ready (legacy name used by player/ASR paths).
bool episodeHasStudySubtitles(LibraryEpisodeItem episode) =>
    episodeHasEnglishStudySubtitles(episode);

/// Hide「预约字幕」only when **both** EN and ZH softsub **files/URLs** exist.
///
/// Catalog flags alone (e.g. skill courses that rely on B站硬字幕) do not count.
/// Chinese-primary narration does not need subtitle files.
bool episodeHasBilingualStudySubtitles(
  LibraryEpisodeItem episode, {
  LibraryCourseData? course,
}) {
  if (course != null &&
      subtitlesOptionalForSpoken(
        spokenLanguageFromCode(course.spokenLanguage),
      )) {
    return true;
  }
  return _hasUsableEnglishSoftsubPath(episode) &&
      _hasUsableChineseSoftsubPath(episode);
}

/// Course-level: every episode has English softsubs.
bool courseHasStudySubtitles(LibraryCourseData course) {
  if (course.episodes.isEmpty) return false;
  if (subtitlesOptionalForSpoken(
    spokenLanguageFromCode(course.spokenLanguage),
  )) {
    return true;
  }
  return course.episodes.every(episodeHasStudySubtitles);
}

/// Course-level: every episode has both EN and ZH softsub paths — no 预约.
bool courseHasBilingualStudySubtitles(LibraryCourseData course) {
  if (course.episodes.isEmpty) return false;
  if (subtitlesOptionalForSpoken(
    spokenLanguageFromCode(course.spokenLanguage),
  )) {
    return true;
  }
  return course.episodes.every(
    (LibraryEpisodeItem ep) =>
        episodeHasBilingualStudySubtitles(ep, course: course),
  );
}

/// True when every episode already has a usable local video file.
bool courseHasAllLocalVideos(LibraryCourseData course) {
  if (course.episodes.isEmpty) return false;
  return course.episodes.every(
    (LibraryEpisodeItem ep) =>
        !ep.videoMissing && isUsableLocalVideoPath(ep.videoAsset),
  );
}

bool courseLooksLikeMinecraft(LibraryCourseData course) {
  final String hay =
      '${course.id} ${course.title} ${course.description} ${course.category}'
          .toLowerCase();
  return hay.contains('minecraft') ||
      hay.contains('我的世界') ||
      hay.contains('麦块') ||
      hay.contains('bv1bwgkzbef1');
}

bool episodeLooksLikeMinecraft(
  LibraryCourseData course,
  LibraryEpisodeItem episode,
) {
  final String hay =
      '${course.id} ${course.title} ${episode.id} ${episode.title} ${episode.videoAsset ?? ''} ${episode.sourceUrl ?? ''}'
          .toLowerCase();
  return hay.contains('minecraft') ||
      hay.contains('我的世界') ||
      hay.contains('麦块') ||
      hay.contains('bv1bwgkzbef1');
}

/// Higher = prefer in video shelves / seeds / focus ranking.
///
/// Priority: bilingual softsubs → English softsubs → local video → Minecraft
/// curated packs → playable remote.
int coursePlayReadinessScore(LibraryCourseData course) {
  if (course.episodes.isEmpty) return 0;
  int score = 0;
  if (courseHasBilingualStudySubtitles(course)) {
    score += 100;
  } else if (courseHasStudySubtitles(course)) {
    score += 70;
  } else {
    final bool anyEn = course.episodes.any(episodeHasEnglishStudySubtitles);
    if (anyEn) score += 40;
  }
  if (courseHasAllLocalVideos(course)) {
    score += 20;
  } else if (course.episodes.any(
    (LibraryEpisodeItem ep) =>
        !ep.videoMissing && isUsableLocalVideoPath(ep.videoAsset),
  )) {
    score += 10;
  }
  if (course.episodes.any((LibraryEpisodeItem ep) => !ep.videoMissing)) {
    score += 5;
  }
  if (courseLooksLikeMinecraft(course)) {
    score += 15;
  }
  return score;
}

int episodePlayReadinessScore(
  LibraryCourseData course,
  LibraryEpisodeItem episode,
) {
  if (episode.videoMissing) return 0;
  int score = 0;
  if (episodeHasBilingualStudySubtitles(episode, course: course)) {
    score += 100;
  } else if (episodeHasEnglishStudySubtitles(episode)) {
    score += 70;
  }
  if (isUsableLocalVideoPath(episode.videoAsset)) {
    score += 20;
  } else if ((episode.videoAsset ?? '').trim().startsWith('http')) {
    score += 5;
  }
  if (episodeLooksLikeMinecraft(course, episode)) {
    score += 15;
  }
  return score;
}

/// Feed-card heuristic when only title/tags are known (no catalog softsub flags).
int feedPlayReadinessScore({
  required String title,
  String description = '',
  List<String> tags = const <String>[],
}) {
  final String hay =
      '$title $description ${tags.join(' ')}'.toLowerCase();
  int score = 0;
  if (hay.contains('双语') ||
      hay.contains('bilingual') ||
      hay.contains('中英字幕') ||
      hay.contains('中英双字幕')) {
    score += 80;
  } else if (hay.contains('英文字幕') ||
      hay.contains('english subtitle') ||
      hay.contains('with subtitles') ||
      hay.contains('硬字幕')) {
    score += 50;
  }
  if (hay.contains('minecraft') ||
      hay.contains('我的世界') ||
      hay.contains('麦块')) {
    score += 20;
  }
  return score;
}
