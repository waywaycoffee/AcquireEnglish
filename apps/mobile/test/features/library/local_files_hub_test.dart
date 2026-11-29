import 'package:common_learn_english/features/library/presentation/library_catalog_provider.dart';
import 'package:common_learn_english/features/library/presentation/library_mock_data.dart';
import 'package:common_learn_english/features/library/presentation/local_files_hub_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Catalog extends LibraryCatalogNotifier {
  @override
  List<LibraryCourseData> build() => const <LibraryCourseData>[
        LibraryCourseData(
          id: 'c',
          title: '课',
          description: '',
          sourceLabel: '本地资源',
          coverImage: '',
          level: 'B1',
          category: '自定义',
          progressPercent: 0,
          totalWords: 0,
          completedEpisodes: 0,
          totalEpisodes: 1,
          lastStudiedStr: '',
          rating: 4,
          episodes: <LibraryEpisodeItem>[
            LibraryEpisodeItem(
              id: 'e',
              numberStr: '01',
              title: '演示视频',
              durationMinutes: 8,
              hasChineseSubtitles: true,
              hasEnglishSubtitles: true,
              completed: false,
              progressPercent: 0,
              coverImage: '',
              videoAsset: '/tmp/ae_missing_demo.mp4',
            ),
          ],
        ),
      ];
}

void main() {
  testWidgets('hub: import section, tab counts, mp4 + srt rows', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [libraryCatalogProvider.overrideWith(_Catalog.new)],
        child: MaterialApp(
          theme: ThemeData(brightness: Brightness.dark),
          home: const LocalFilesHubScreen(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('导入外部资源'), findsOneWidget);
    expect(find.text('全部 2'), findsOneWidget);
    expect(find.text('视频 1'), findsOneWidget);
    expect(find.text('字幕 1'), findsOneWidget);
    expect(find.text('演示视频.mp4'), findsOneWidget);
    expect(find.text('演示视频.srt'), findsOneWidget);
    expect(find.text('本地存储'), findsOneWidget);
  });
}
