import 'package:common_learn_english/features/community/data/authorized_channel_course_builder.dart';
import 'package:common_learn_english/features/import_course/data/bilibili_episode_prepare.dart';
import 'package:common_learn_english/features/sync/data/acquire_api_client.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('authorized OSS course binds softsub urls for preview catalog', () {
    final course = buildAuthorizedChannelCourse(
      const AcquireDailyFeedItemDto(
        id: 'oss-bob-demo',
        bvid: '0fSCTS6gftw',
        title: 'Bob demo',
        watchUrl:
            '/api/content/media/oss-redirect?rel=misc%2Fword_clips%2Fsamples%2Fbob%2F0fSCTS6gftw.mp4',
        source: 'authorized',
        reason: 'interest_loose',
        authorId: 'bob',
        subtitleEnUrl:
            '/api/content/media/oss-redirect?rel=misc%2Fword_clips%2Fsamples%2Fbob%2F0fSCTS6gftw.en.srt',
        subtitleZhUrl:
            '/api/content/media/oss-redirect?rel=misc%2Fword_clips%2Fsamples%2Fbob%2F0fSCTS6gftw.zh.srt',
      ),
    );
    expect(course, isNotNull);
    final ep = course!.episodes.single;
    expect(isUsableSubtitlePath(ep.enSubtitleAsset), isTrue);
    expect(isUsableSubtitlePath(ep.cnSubtitleAsset), isTrue);
    expect(ep.enSubtitleAsset, contains('0fSCTS6gftw.en.srt'));
    expect(ep.cnSubtitleAsset, contains('0fSCTS6gftw.zh.srt'));
  });

  test('softsubRelBesideVideo recovers when feed omitted urls', () {
    final course = buildAuthorizedChannelCourse(
      const AcquireDailyFeedItemDto(
        id: 'oss-reading',
        bvid: 'opaque',
        title: 'See Talk',
        watchUrl:
            '/api/content/media/oss-redirect?rel=reading%2Fsee_talk%2F001%2Fvideo.mp4',
        source: 'authorized',
        reason: 'interest_loose',
      ),
    );
    expect(course, isNotNull);
    expect(
      course!.episodes.single.enSubtitleAsset,
      contains('video.en.srt'),
    );
    expect(isUsableSubtitlePath(course.episodes.single.enSubtitleAsset), isTrue);
  });
}
