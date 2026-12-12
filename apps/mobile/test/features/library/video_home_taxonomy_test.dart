import 'package:common_learn_english/features/library/data/video_home_taxonomy.dart';
import 'package:common_learn_english/features/library/presentation/library_mock_data.dart';
import 'package:common_learn_english/features/library/presentation/widgets/video_home_categories_view.dart';
import 'package:common_learn_english/features/sync/data/acquire_api_client.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('taxonomy keywords align feed and course matchers', () {
    final VideoHomeCategory ted = videoCategoryById('ted')!;
    final LibraryCourseData course = LibraryCourseData(
      id: '1',
      title: 'TED Talk: Power',
      description: '',
      sourceLabel: 'B站',
      coverImage: '',
      level: 'B1',
      category: 'general',
      progressPercent: 0,
      totalWords: 0,
      completedEpisodes: 0,
      totalEpisodes: 1,
      lastStudiedStr: '',
      rating: 4,
      episodes: const <LibraryEpisodeItem>[],
    );
    expect(ted.matchesCourse(course), isTrue);
    expect(
      ted.matchesFeed(title: 'TED Talk: Power', tags: const <String>['speech']),
      isTrue,
    );
    expect(ted.matchesFeed(title: 'Airport Dialogue'), isFalse);

    final List<VideoHomeShelfItem> items = videoHomeShelfItemsFor(
      category: ted,
      feed: const <AcquireDailyFeedItemDto>[
        AcquireDailyFeedItemDto(
          id: '1',
          bvid: 'BV1',
          title: 'TED Talk: Power',
          watchUrl: 'https://bilibili.com/1',
        ),
        AcquireDailyFeedItemDto(
          id: '2',
          bvid: 'BV2',
          title: 'Airport Dialogue',
          watchUrl: 'https://bilibili.com/2',
        ),
      ],
      courses: <LibraryCourseData>[course],
    );
    expect(items.length, 2);
  });

  test('short token ai does not false-positive on daily/said', () {
    final VideoHomeCategory tech = videoCategoryById('interest_tech')!;
    expect(tech.matchesFeed(title: 'My daily said wait again'), isFalse);
    expect(
      tech.matchesFeed(title: 'Artificial intelligence robot review'),
      isTrue,
    );
  });

  test('matched_tag alone does not place video into TED', () {
    final VideoHomeCategory ted = videoCategoryById('ted')!;
    expect(
      ted.matchesFeed(
        title: 'Airport check-in dialogue practice',
        tags: const <String>['ted'],
      ),
      isFalse,
    );
  });

  test('exclusive best column for travel vs campus', () {
    final VideoHomeCategory? best = bestInterestOrSkillCategoryForFeed(
      title: 'Travel vlog airport hotel sightseeing',
    );
    expect(best?.id, 'interest_travel');
  });

  test('games column matches Minecraft titles', () {
    final VideoHomeCategory games = videoCategoryById('interest_games')!;
    expect(games.matchesFeed(title: '我的世界英语课 #1 中英字幕'), isTrue);
    expect(
      games.matchesFeed(title: 'Minecraft slow English for kids'),
      isTrue,
    );
  });

  test('shelf items prefer subtitle-ready courses first', () {
    final VideoHomeCategory games = videoCategoryById('interest_games')!;
    final LibraryCourseData bare = LibraryCourseData(
      id: 'bare-game',
      title: '游戏实况 no subs',
      description: '',
      sourceLabel: 'B站',
      coverImage: '',
      level: 'A2',
      category: 'games',
      progressPercent: 0,
      totalWords: 0,
      completedEpisodes: 0,
      totalEpisodes: 1,
      lastStudiedStr: '',
      rating: 4,
      episodes: const <LibraryEpisodeItem>[
        LibraryEpisodeItem(
          id: 'bare-1',
          numberStr: '1',
          title: 'ep1',
          durationMinutes: 10,
          completed: false,
          progressPercent: 0,
          coverImage: '',
          videoMissing: false,
          hasEnglishSubtitles: false,
          hasChineseSubtitles: false,
        ),
      ],
    );
    final LibraryCourseData ready = LibraryCourseData(
      id: 'mc-ready',
      title: '我的世界英语课',
      description: 'minecraft',
      sourceLabel: 'B站',
      coverImage: '',
      level: 'A2',
      category: 'games',
      progressPercent: 0,
      totalWords: 0,
      completedEpisodes: 0,
      totalEpisodes: 1,
      lastStudiedStr: '',
      rating: 4,
      episodes: const <LibraryEpisodeItem>[
        LibraryEpisodeItem(
          id: 'mc-1',
          numberStr: '1',
          title: 'ep1',
          durationMinutes: 10,
          completed: false,
          progressPercent: 0,
          coverImage: '',
          videoMissing: false,
          hasEnglishSubtitles: true,
          hasChineseSubtitles: false,
          enSubtitleAsset: 'https://example.com/en.srt',
        ),
      ],
    );
    final List<VideoHomeShelfItem> items = videoHomeShelfItemsFor(
      category: games,
      feed: const <AcquireDailyFeedItemDto>[],
      courses: <LibraryCourseData>[bare, ready],
    );
    expect(items.map((VideoHomeShelfItem e) => e.course?.id).toList(),
        <String>['mc-ready', 'bare-game']);
  });

  test('featured home rails append selected interests after core rails', () {
    final List<VideoHomeCategory> rails = videoHomeFeaturedRails(
      interestIds: const <String>['games', 'travel', 'games'],
    );
    expect(
      rails.map((VideoHomeCategory c) => c.id).toList(),
      <String>[
        'daily_pick',
        'course_pack',
        'bob',
        'volka',
        'ted',
        'oral',
        'interest_games',
        'interest_travel',
        'for_you',
      ],
    );
  });

  test('featured home rails include all interests when none selected', () {
    final List<String> ids = videoHomeFeaturedRails()
        .map((VideoHomeCategory c) => c.id)
        .toList();
    expect(
      ids.take(6),
      <String>['daily_pick', 'course_pack', 'bob', 'volka', 'ted', 'oral'],
    );
    expect(ids.last, 'for_you');
    expect(ids, contains('interest_travel'));
    expect(ids, contains('interest_daily'));
  });

  test('a series collapses to one shelf card', () {
    AcquireDailyFeedItemDto feed(String id, List<String> tags) =>
        AcquireDailyFeedItemDto(
          id: id,
          bvid: id,
          title: id,
          watchUrl: 'https://example.com/$id',
          tags: tags,
        );
    final List<VideoHomeShelfItem> collapsed = collapseShelfCollections(
      <VideoHomeShelfItem>[
        VideoHomeShelfItem.feed(feed('a', <String>['series:friends'])),
        VideoHomeShelfItem.feed(feed('b', <String>['series:friends'])),
        VideoHomeShelfItem.feed(feed('c', <String>['loose'])),
      ],
    );
    expect(collapsed.map((VideoHomeShelfItem item) => item.title).toList(),
        <String>['a', 'c']);
    expect(collapsed.first.isCollection, isTrue);
    expect(collapsed.last.isCollection, isFalse);
  });
}
