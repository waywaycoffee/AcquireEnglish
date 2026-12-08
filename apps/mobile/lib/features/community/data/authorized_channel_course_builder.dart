import '../../library/data/authorized_cover_paths.dart';
import '../../library/presentation/library_mock_data.dart';
import '../../sync/data/acquire_api_client.dart';

/// Build a playable library course for Bob/Volka / catalog OSS videos.
///
/// Prefer feed `subtitleEnUrl` / `subtitleZhUrl` (catalog-accurate). Fall back
/// to guessing softsub rels beside an OSS mp4 watchUrl.
LibraryCourseData? buildAuthorizedChannelCourse(AcquireDailyFeedItemDto item) {
  if (item.source.trim().toLowerCase() != 'authorized') {
    return null;
  }
  final String watch = item.watchUrl.trim();
  if (watch.isEmpty) {
    return null;
  }
  final String youtubeId = item.bvid.trim();
  final String channel = (item.authorId ?? '').trim().toLowerCase();
  final String channelKey =
      channel == 'bob' || channel == 'volka' ? channel : 'authorized';
  final String courseId = item.id.trim().isNotEmpty
      ? item.id.trim()
      : 'authorized-$channelKey-${youtubeId.isEmpty ? 'video' : youtubeId}';
  final String episodeId = '$courseId-ep1';
  final String rawCover = (item.coverUrl ?? '').trim();
  final String cover = rawCover.isNotEmpty && !isLegacyYoutubeCover(rawCover)
      ? rawCover
      : authorizedFrameCoverPath(channel: channelKey, youtubeId: youtubeId);
  final String enSub = _authorizedSubtitleUrl(
    feedUrl: item.subtitleEnUrl,
    watchUrl: watch,
    channel: channelKey,
    youtubeId: youtubeId,
    lang: 'en',
  );
  final String zhSub = _authorizedSubtitleUrl(
    feedUrl: item.subtitleZhUrl,
    watchUrl: watch,
    channel: channelKey,
    youtubeId: youtubeId,
    lang: 'zh',
  );

  final List<LibrarySubtitleTrackItem> tracks = <LibrarySubtitleTrackItem>[];
  if (enSub.isNotEmpty) {
    tracks.add(
      LibrarySubtitleTrackItem(
        languageCode: 'en',
        languageLabel: 'English',
        path: enSub,
      ),
    );
  }
  if (zhSub.isNotEmpty) {
    tracks.add(
      LibrarySubtitleTrackItem(
        languageCode: 'zh',
        languageLabel: '中文',
        path: zhSub,
      ),
    );
  }

  return LibraryCourseData(
    id: courseId,
    title: item.title.trim().isEmpty ? 'Authorized English lesson' : item.title,
    sourceLabel: item.author.trim().isEmpty
        ? (channelKey == 'bob'
            ? 'Bob the Canadian'
            : channelKey == 'volka'
                ? 'Volka English'
                : 'Authorized')
        : item.author,
    category: channelKey == 'volka' ? 'listening' : 'oral',
    level: channelKey == 'volka' ? 'A1' : 'A2',
    description: (item.description ?? '').trim().isEmpty
        ? 'Authorized ${item.author} lesson with English captions.'
        : item.description!.trim(),
    coverImage: cover.isEmpty
        ? authorizedFrameCoverPath(channel: channelKey, youtubeId: youtubeId)
        : cover,
    totalEpisodes: 1,
    completedEpisodes: 0,
    progressPercent: 0,
    totalWords: 0,
    lastStudiedStr: '',
    rating: 0,
    spokenLanguage: 'en',
    episodes: <LibraryEpisodeItem>[
      LibraryEpisodeItem(
        id: episodeId,
        numberStr: '1',
        title: item.title,
        durationMinutes: ((item.durationSec ?? 600) / 60).round().clamp(1, 180),
        hasChineseSubtitles: zhSub.isNotEmpty,
        hasEnglishSubtitles: enSub.isNotEmpty,
        completed: false,
        progressPercent: 0,
        coverImage: cover,
        videoAsset: watch,
        sourceUrl: watch,
        enSubtitleAsset: enSub.isEmpty ? null : enSub,
        cnSubtitleAsset: zhSub.isEmpty ? null : zhSub,
        subtitleTracks: tracks,
      ),
    ],
  );
}

String _authorizedSubtitleUrl({
  required String? feedUrl,
  required String watchUrl,
  required String channel,
  required String youtubeId,
  required String lang,
}) {
  final String fromFeed = (feedUrl ?? '').trim();
  if (fromFeed.isNotEmpty) {
    return fromFeed;
  }
  final String fromOssMp4 = _subtitleRedirectFromOssMp4Watch(watchUrl, lang);
  if (fromOssMp4.isNotEmpty) {
    return fromOssMp4;
  }
  if (lang != 'en' || youtubeId.isEmpty) {
    return '';
  }
  final String ch = channel == 'volka' ? 'volka' : 'bob';
  final String rel = 'misc/word_clips/samples/$ch/$youtubeId.en.srt';
  return Uri(
    path: '/api/content/media/oss-redirect',
    queryParameters: <String, String>{'rel': rel},
  ).toString();
}

/// Guess softsub rel next to an OSS mp4 when the feed omitted subtitle URLs.
///
/// Layouts:
/// - `…/foo.mp4` → `…/foo.{lang}.srt` (Bob, see_talk `video.en.srt`)
/// - `…/NN/video.mp4` or `…/hl/…/video.mp4` → prefer `…/en.srt` when the stem
///   is exactly `video` under course/ (minecraft / drama hl). see_talk keeps
///   `video.en.srt` via the first rule when path starts with `reading/`.
String _subtitleRedirectFromOssMp4Watch(String watchUrl, String lang) {
  final Uri? uri = Uri.tryParse(watchUrl);
  if (uri == null) {
    return '';
  }
  final String rel = uri.queryParameters['rel'] ?? '';
  if (rel.isEmpty || !rel.toLowerCase().endsWith('.mp4')) {
    return '';
  }
  final String srtRel = softsubRelBesideVideo(rel, lang);
  if (srtRel.isEmpty) {
    return '';
  }
  return Uri(
    path: uri.path.isEmpty ? '/api/content/media/oss-redirect' : uri.path,
    queryParameters: <String, String>{'rel': srtRel},
  ).toString();
}

/// Shared softsub naming next to an OSS video relative path.
String softsubRelBesideVideo(String videoRel, String lang) {
  final String rel = videoRel.trim().replaceAll('\\', '/');
  if (!rel.toLowerCase().endsWith('.mp4')) {
    return '';
  }
  final String code = lang.trim().toLowerCase();
  if (code != 'en' && code != 'zh') {
    return '';
  }
  // course/{slug}/NN/video.mp4 and …/hl/{clip}/video.mp4 use folder en.srt.
  if (rel.startsWith('course/') && rel.endsWith('/video.mp4')) {
    return '${rel.substring(0, rel.length - 'video.mp4'.length)}$code.srt';
  }
  // Default: stem.en.srt beside the mp4 (reading/see_talk, bob clips, …).
  return '${rel.substring(0, rel.length - 4)}.$code.srt';
}

LibraryEpisodeItem? findAuthorizedEpisode(
  List<LibraryCourseData> courses,
  AcquireDailyFeedItemDto item,
) {
  final String wantId = item.id.trim();
  final String wantWatch = item.watchUrl.trim();
  for (final LibraryCourseData course in courses) {
    if (wantId.isNotEmpty && course.id == wantId) {
      return course.episodes.firstOrNull;
    }
    for (final LibraryEpisodeItem episode in course.episodes) {
      final String asset = (episode.videoAsset ?? '').trim();
      final String source = (episode.sourceUrl ?? '').trim();
      if (wantWatch.isNotEmpty &&
          (asset == wantWatch || source == wantWatch)) {
        return episode;
      }
    }
  }
  return null;
}
