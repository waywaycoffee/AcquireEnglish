import 'package:common_learn_english/features/ear_grind/data/ear_grind_sources.dart';
import 'package:common_learn_english/features/library/presentation/library_mock_data.dart';
import 'package:common_learn_english/features/reading/domain/reading_doc.dart';
import 'package:common_learn_english/features/reading/presentation/reading_library_provider.dart';
import 'package:common_learn_english/features/words/domain/foundation_media.dart';
import 'package:flutter_test/flutter_test.dart';

LibraryCourseData _course({
  required String id,
  required String category,
  required List<LibraryEpisodeItem> episodes,
  String title = 'Course',
}) {
  return LibraryCourseData(
    id: id,
    title: title,
    description: '',
    sourceLabel: '',
    coverImage: '',
    level: '',
    category: category,
    progressPercent: 0,
    totalWords: 0,
    completedEpisodes: 0,
    totalEpisodes: episodes.length,
    lastStudiedStr: '',
    rating: 0,
    episodes: episodes,
  );
}

LibraryEpisodeItem _ep({
  required String id,
  required String title,
  String? videoAsset,
  bool videoMissing = false,
  int progressPercent = 0,
}) {
  return LibraryEpisodeItem(
    id: id,
    numberStr: '01',
    title: title,
    durationMinutes: 10,
    hasChineseSubtitles: false,
    hasEnglishSubtitles: false,
    completed: false,
    progressPercent: progressPercent,
    coverImage: '',
    totalTimeStr: '10:00',
    videoAsset: videoAsset,
    videoMissing: videoMissing,
  );
}

void main() {
  test('片库可听 keeps ECS paths and drops netdisk', () {
    final List<EarGrindPlayableItem> items = buildEarGrindLibraryInstantItems(
      <LibraryCourseData>[
        _course(
          id: 'netdisk-series-1',
          category: 'netdisk',
          episodes: <LibraryEpisodeItem>[
            _ep(
              id: 'nd-1',
              title: 'Drama',
              videoAsset: 'https://pan.example/play.mp4',
            ),
          ],
        ),
        _course(
          id: 'bilibili-BV1',
          category: 'bilibili',
          episodes: <LibraryEpisodeItem>[
            _ep(
              id: 'ep-ecs',
              title: 'Cached',
              videoAsset: '/media/course/demo/01/video.mp4',
            ),
            _ep(
              id: 'ep-remote',
              title: 'Bilibili only',
              videoAsset: 'https://www.bilibili.com/video/BV1',
            ),
          ],
        ),
        _course(
          id: 'oral_core_9000',
          category: '官方课',
          title: '口语句型',
          episodes: <LibraryEpisodeItem>[
            _ep(
              id: 'oral_core_9000-01',
              title: 'Lesson 1',
              videoAsset: '/media/course/oral_core_9000/01/video.mp4',
            ),
          ],
        ),
      ],
    );

    expect(items.map((EarGrindPlayableItem e) => e.id), <String>['ep-ecs']);
  });

  test('我看过的 includes progress episodes and skips uncached netdisk', () {
    final List<EarGrindPlayableItem> items = buildEarGrindWatchedItems(
      watchedKeys: <String>{'ep-watched'},
      courses: <LibraryCourseData>[
        _course(
          id: 'youtube-1',
          category: 'youtube',
          episodes: <LibraryEpisodeItem>[
            _ep(
              id: 'ep-watched',
              title: 'Watched',
              videoAsset: '/media/oral/yt/01/video.mp4',
            ),
            _ep(
              id: 'ep-progress',
              title: 'In progress',
              videoAsset: '/media/oral/yt/02/video.mp4',
              progressPercent: 40,
            ),
          ],
        ),
        _course(
          id: 'netdisk-series-x',
          category: 'baidu_netdisk',
          episodes: <LibraryEpisodeItem>[
            _ep(
              id: 'nd-watched',
              title: 'Netdisk',
              videoAsset: 'https://api.example/netdisk/play/1',
              progressPercent: 90,
            ),
          ],
        ),
      ],
    );

    expect(
      items.map((EarGrindPlayableItem e) => e.id).toList(),
      <String>['ep-watched', 'ep-progress'],
    );
  });

  test('我读过的 resolves reading media urls', () {
    final List<EarGrindPlayableItem> items = buildEarGrindReadingItems(
      library: ReadingLibraryState(
        userDocs: <ReadingDoc>[
          const ReadingDoc(
            id: 'doc-1',
            title: 'Wizard',
            sourceType: ReadingSourceType.catalog,
            plainText: 'Once upon a time',
            sourceLabel: '有声',
          ),
        ],
        progress: <String, ReadingProgress>{
          'doc-1': ReadingProgress(
            docId: 'doc-1',
            percent: 0.2,
            lastOpenedAt: DateTime(2026, 1, 1),
          ),
        },
        ready: true,
      ),
      manifest: const FoundationMediaManifest(
        version: 1,
        count: 1,
        items: <FoundationMediaItem>[
          FoundationMediaItem(
            bookId: 'reading',
            key: 'doc-1',
            audioUrl: '/media/reading/doc-1/audio.mp3',
          ),
        ],
      ),
    );

    expect(items, hasLength(1));
    expect(items.first.mediaPath, '/media/reading/doc-1/audio.mp3');
    expect(items.first.isVideo, isFalse);
  });

  test('短句磨耳朵 builds oral_core relative video paths', () {
    final List<EarGrindPlayableItem> items = buildEarGrindOralCoreItems(
      courses: <LibraryCourseData>[
        _course(
          id: 'oral_core_9000',
          category: '官方课',
          title: '英语核心口语句型9000句',
          episodes: <LibraryEpisodeItem>[
            _ep(
              id: 'oral_core_9000-01',
              title: '第1课',
              videoAsset: '/media/course/oral_core_9000/01/video.mp4',
            ),
          ],
        ),
      ],
    );
    expect(items, hasLength(1));
    expect(
      items.first.mediaPath,
      '/media/course/oral_core_9000/01/video.mp4',
    );
  });
}
