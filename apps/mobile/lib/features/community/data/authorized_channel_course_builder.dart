import '../../library/presentation/library_mock_data.dart';
import '../../sync/data/acquire_api_client.dart';

/// Build a playable library course for Bob/Volka authorized videos.
///
/// V1.3: video plays from YouTube (`watchUrl`); English softsubs come from OSS
/// (`misc/word_clips/samples/{bob|volka}/{id}.en.srt` via oss-redirect).
/// Legacy OSS mp4 watchUrls still work as offline fallback.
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
  final String cover = (item.coverUrl ?? '').trim();
  final String enSub = _authorizedEnSubtitleUrl(
    watchUrl: watch,
    channel: channelKey,
    youtubeId: youtubeId,
  );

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
        ? (youtubeId.isEmpty
            ? ''
            : 'https://i.ytimg.com/vi/$youtubeId/hqdefault.jpg')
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
        hasChineseSubtitles: false,
        hasEnglishSubtitles: enSub.isNotEmpty,
        completed: false,
        progressPercent: 0,
        coverImage: cover,
        videoAsset: watch,
        sourceUrl: watch,
        enSubtitleAsset: enSub.isEmpty ? null : enSub,
        subtitleTracks: enSub.isEmpty
            ? const <LibrarySubtitleTrackItem>[]
            : <LibrarySubtitleTrackItem>[
                LibrarySubtitleTrackItem(
                  languageCode: 'en',
                  languageLabel: 'English',
                  path: enSub,
                ),
              ],
      ),
    ],
  );
}

String _authorizedEnSubtitleUrl({
  required String watchUrl,
  required String channel,
  required String youtubeId,
}) {
  final String fromOssMp4 = _subtitleRedirectFromOssMp4Watch(watchUrl);
  if (fromOssMp4.isNotEmpty) {
    return fromOssMp4;
  }
  if (youtubeId.isEmpty) {
    return '';
  }
  final String ch = channel == 'volka' ? 'volka' : 'bob';
  final String rel = 'misc/word_clips/samples/$ch/$youtubeId.en.srt';
  return Uri(
    path: '/api/content/media/oss-redirect',
    queryParameters: <String, String>{'rel': rel},
  ).toString();
}

String _subtitleRedirectFromOssMp4Watch(String watchUrl) {
  // Legacy: /api/content/media/oss-redirect?rel=.../id.mp4 → .../id.en.srt
  final Uri? uri = Uri.tryParse(watchUrl);
  if (uri == null) {
    return '';
  }
  final String rel = uri.queryParameters['rel'] ?? '';
  if (rel.isEmpty || !rel.endsWith('.mp4')) {
    return '';
  }
  final String srtRel = '${rel.substring(0, rel.length - 4)}.en.srt';
  return Uri(
    path: uri.path.isEmpty ? '/api/content/media/oss-redirect' : uri.path,
    queryParameters: <String, String>{'rel': srtRel},
  ).toString();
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
