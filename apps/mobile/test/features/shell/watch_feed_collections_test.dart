import 'package:common_learn_english/features/library/presentation/library_mock_data.dart';
import 'package:common_learn_english/features/shell/presentation/watch_feed_screen.dart';
import 'package:common_learn_english/features/shell/presentation/watch_swipe.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

LibraryEpisodeItem _episode(
  String id,
  String number, {
  int progress = 0,
  bool completed = false,
  String? sourceUrl,
  String? videoAsset,
}) {
  return LibraryEpisodeItem(
    id: id,
    numberStr: number,
    title: '第 $number 集',
    durationMinutes: 10,
    hasChineseSubtitles: false,
    hasEnglishSubtitles: true,
    completed: completed,
    progressPercent: progress,
    coverImage: '',
    sourceUrl: sourceUrl,
    videoAsset: videoAsset,
  );
}

LibraryCourseData _course(
  String id, {
  String? title,
  String sourceLabel = '',
  int? studiedAt,
  List<LibraryEpisodeItem>? episodes,
}) {
  final List<LibraryEpisodeItem> items =
      episodes ?? <LibraryEpisodeItem>[_episode('$id-1', '1')];
  return LibraryCourseData(
    id: id,
    title: title ?? id,
    description: '',
    sourceLabel: sourceLabel,
    coverImage: '',
    level: '',
    category: '',
    progressPercent: 0,
    totalWords: 0,
    completedEpisodes: 0,
    totalEpisodes: items.length,
    lastStudiedStr: '',
    lastStudiedAtMs: studiedAt,
    rating: 0,
    episodes: items,
  );
}

void main() {
  test('a YouTube link still on the network asks for a ladder', () {
    final LibraryCourseData remote = _course(
      'youtube-abc',
      episodes: <LibraryEpisodeItem>[
        _episode('yt-1', '1', sourceUrl: 'https://www.youtube.com/watch?v=abc'),
      ],
    );
    final LibraryCourseData saved = _course(
      'youtube-abc',
      episodes: <LibraryEpisodeItem>[
        _episode(
          'yt-1',
          '1',
          sourceUrl: 'https://www.youtube.com/watch?v=abc',
          videoAsset: '/storage/emulated/0/Movies/abc.mp4',
        ),
      ],
    );
    final LibraryCourseData bilibili = _course('bilibili-BV1');

    expect(courseNeedsYoutubeLadder(remote), isTrue);
    expect(episodeNeedsYoutubeLadder(remote, remote.episodes.first), isTrue);
    expect(courseNeedsYoutubeLadder(saved), isFalse);
    expect(courseNeedsYoutubeLadder(bilibili), isFalse);
  });

  test('recent collection stays first without reshuffling the rest', () {
    final List<LibraryCourseData> pinned =
        pinRecentCollections(<LibraryCourseData>[
          _course('a'),
          _course('b', studiedAt: 20),
          _course('c', studiedAt: 20),
          _course('d', studiedAt: 5),
        ]);

    expect(
      pinned.map((LibraryCourseData course) => course.id).toList(),
      <String>['b', 'c', 'd', 'a'],
    );
  });

  test('episode pages follow Bilibili groups of 20', () {
    expect(episodePickerPage(0), 0);
    expect(episodePickerPage(19), 0);
    expect(episodePickerPage(20), 1);
    expect(episodePickerPage(41), 2);
  });

  test('resume stays on the in-progress episode', () {
    final LibraryCourseData course = _course(
      'show',
      episodes: <LibraryEpisodeItem>[
        _episode('e1', '1', progress: 100, completed: true),
        _episode('e2', '2', progress: 40),
        _episode('e3', '3'),
      ],
    );

    expect(resumeEpisode(course)?.id, 'e2');
    expect(episodeChipLabel(course.episodes[1], 1), '2');
  });

  test('second row narrows the lane and the first row changes it', () {
    final List<LibraryCourseData> all = <LibraryCourseData>[
      _course('trip', title: '日本旅行 vlog'),
      _course('toon', title: '少儿动画英语'),
      _course('talk', title: 'TED 演讲'),
    ];

    expect(
      watchCoursesFor(
        all: all,
        lane: WatchLaneId.recommend,
        fineId: 'interest_travel',
      ).map((LibraryCourseData course) => course.id),
      <String>['trip'],
    );
    expect(
      watchCoursesFor(
        all: all,
        lane: WatchLaneId.cartoon,
        fineId: 'kids',
      ).map((LibraryCourseData course) => course.id),
      <String>['toon'],
    );
    expect(
      watchCoursesFor(
        all: all,
        lane: WatchLaneId.film,
        fineId: 'all',
      ).map((LibraryCourseData course) => course.id),
      isNot(contains('toon')),
    );
    expect(watchFinesFor(WatchLaneId.study).map((WatchFine fine) => fine.label),
        contains('考试'));
  });

  test('film includes shows and talks without unrelated pronunciation lessons', () {
    final all = [
      _course('series', title: '绝望主妇'),
      _course('phonics', title: '发音之旅 48 个音标'),
      _course('speech', title: 'TED 演讲'),
    ];
    expect(
      watchCoursesFor(all: all, lane: WatchLaneId.film, fineId: 'all')
          .map((course) => course.id),
      unorderedEquals(['series', 'speech']),
    );
  });

  test('popular cartoons and big games land in their chips', () {
    final List<LibraryCourseData> all = <LibraryCourseData>[
      _course('peppa', title: '小猪佩奇 Peppa Pig English'),
      _course('paw', title: '汪汪队立大功 英文版'),
      _course('wow', title: 'Wow English Season 1'),
      _course('zelda', title: '塞尔达传说 王国之泪 英语'),
      _course('volka', title: 'Can You Keep Up', sourceLabel: 'Volka English'),
    ];

    expect(
      watchCoursesFor(all: all, lane: WatchLaneId.cartoon, fineId: 'kids')
          .map((LibraryCourseData course) => course.id),
      <String>['peppa', 'paw', 'wow'],
    );
    expect(
      watchCoursesFor(
        all: all,
        lane: WatchLaneId.recommend,
        fineId: 'interest_games',
      ).map((LibraryCourseData course) => course.id),
      <String>['zelda'],
    );
    expect(
      watchCoursesFor(all: all, lane: WatchLaneId.film, fineId: 'all')
          .map((LibraryCourseData course) => course.id),
      isNot(contains('volka')),
    );
    expect(
      watchCoursesFor(
        all: all,
        lane: WatchLaneId.recommend,
        fineId: 'interest_daily',
      ).map((LibraryCourseData course) => course.id),
      contains('volka'),
    );
  });

  test('an upward center swipe goes to the next video', () {
    WatchSwipeSession.arm(
      const <WatchSwipeStop>[
        WatchSwipeStop(courseId: 'a', episodeId: 'a1', title: 'A'),
        WatchSwipeStop(courseId: 'b', episodeId: 'b1', title: 'B'),
      ],
      0,
    );
    expect(
      watchSwipeMove(
        start: const Offset(160, 200),
        delta: const Offset(0, -120),
        size: const Size(400, 800),
      ),
      WatchSwipeMove.next,
    );
    expect(
      watchSwipeMove(
        start: const Offset(20, 200),
        delta: const Offset(0, -120),
        size: const Size(400, 800),
      ),
      WatchSwipeMove.none,
    );
    expect(WatchSwipeSession.step(WatchSwipeMove.next)?.episodeId, 'b1');
    expect(WatchSwipeSession.step(WatchSwipeMove.next), isNull);
  });
}
