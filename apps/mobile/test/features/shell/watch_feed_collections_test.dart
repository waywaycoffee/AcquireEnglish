import 'package:common_learn_english/features/library/presentation/library_mock_data.dart';
import 'package:common_learn_english/features/shell/presentation/watch_feed_screen.dart';
import 'package:flutter_test/flutter_test.dart';

LibraryEpisodeItem _episode(
  String id,
  String number, {
  int progress = 0,
  bool completed = false,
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
  );
}

LibraryCourseData _course(
  String id, {
  int? studiedAt,
  List<LibraryEpisodeItem>? episodes,
}) {
  final List<LibraryEpisodeItem> items =
      episodes ?? <LibraryEpisodeItem>[_episode('$id-1', '1')];
  return LibraryCourseData(
    id: id,
    title: id,
    description: '',
    sourceLabel: '',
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
}
