import 'package:common_learn_english/features/community/data/authorized_channel_course_builder.dart';
import 'package:common_learn_english/features/import_course/data/netdisk_local_download.dart';
import 'package:common_learn_english/features/sync/data/acquire_api_client.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('looksLikeApiContentMediaPath recognizes oss-redirect', () {
    expect(
      looksLikeApiContentMediaPath(
        '/api/content/media/oss-redirect?rel=reading/see_talk/001/video.mp4',
      ),
      isTrue,
    );
    expect(looksLikeApiContentMediaPath('/media/course/x/01/video.mp4'), isTrue);
    expect(looksLikeApiContentMediaPath('/data/local/tmp/a.mp4'), isFalse);
  });

  test('softsubRelBesideVideo matches catalog layouts', () {
    expect(
      softsubRelBesideVideo('reading/see_talk/001/video.mp4', 'en'),
      'reading/see_talk/001/video.en.srt',
    );
    expect(
      softsubRelBesideVideo('misc/word_clips/samples/bob/0fSCTS6gftw.mp4', 'zh'),
      'misc/word_clips/samples/bob/0fSCTS6gftw.zh.srt',
    );
    expect(
      softsubRelBesideVideo('course/minecraft-easy-english/01/video.mp4', 'en'),
      'course/minecraft-easy-english/01/en.srt',
    );
    expect(
      softsubRelBesideVideo(
        'course/desperate-housewives/hl/dh-s01e01-funeral/video.mp4',
        'zh',
      ),
      'course/desperate-housewives/hl/dh-s01e01-funeral/zh.srt',
    );
  });

  test('buildAuthorizedChannelCourse prefers feed subtitle urls', () {
    final course = buildAuthorizedChannelCourse(
      const AcquireDailyFeedItemDto(
        id: 'oss-reading-see_talk-001-video',
        bvid: 'opaque',
        title: 'See Talk 001',
        watchUrl:
            '/api/content/media/oss-redirect?rel=reading%2Fsee_talk%2F001%2Fvideo.mp4',
        source: 'authorized',
        reason: 'interest_loose',
        authorId: 'catalog',
        subtitleEnUrl:
            '/api/content/media/oss-redirect?rel=reading%2Fsee_talk%2F001%2Fvideo.en.srt',
        subtitleZhUrl:
            '/api/content/media/oss-redirect?rel=reading%2Fsee_talk%2F001%2Fvideo.zh.srt',
      ),
    );
    expect(course, isNotNull);
    final ep = course!.episodes.single;
    expect(ep.videoAsset, contains('oss-redirect'));
    expect(ep.enSubtitleAsset, contains('video.en.srt'));
    expect(ep.cnSubtitleAsset, contains('video.zh.srt'));
    expect(ep.hasChineseSubtitles, isTrue);
    expect(ep.hasEnglishSubtitles, isTrue);
  });

  test('buildAuthorizedChannelCourse guesses course/en.srt for hl clips', () {
    final course = buildAuthorizedChannelCourse(
      const AcquireDailyFeedItemDto(
        id: 'oss-hl',
        bvid: 'opaque',
        title: 'HL',
        watchUrl:
            '/api/content/media/oss-redirect?rel=course%2Fdesperate-housewives%2Fhl%2Fclip%2Fvideo.mp4',
        source: 'authorized',
        reason: 'interest_loose',
      ),
    );
    expect(course, isNotNull);
    expect(
      course!.episodes.single.enSubtitleAsset,
      contains('desperate-housewives%2Fhl%2Fclip%2Fen.srt'),
    );
  });
}
