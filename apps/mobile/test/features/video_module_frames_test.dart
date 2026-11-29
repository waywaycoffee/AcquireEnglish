import 'package:common_learn_english/features/library/presentation/library_mock_data.dart';
import 'package:common_learn_english/features/library/presentation/widgets/video_home_categories_view.dart';
import 'package:common_learn_english/features/player/domain/subtitle_vocab_freq.dart';
import 'package:common_learn_english/features/player/presentation/pdf_export_preview_screen.dart';
import 'package:common_learn_english/features/player/presentation/player_mock_state.dart';
import 'package:common_learn_english/features/player/presentation/script_book_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

LibraryEpisodeItem _ep({required bool en, required bool cn}) =>
    LibraryEpisodeItem(
      id: 'e1',
      numberStr: '1',
      title: 'ep',
      durationMinutes: 5,
      hasChineseSubtitles: cn,
      hasEnglishSubtitles: en,
      completed: false,
      progressPercent: 0,
      coverImage: '',
    );

LibraryCourseData _course(String title, {bool en = true, bool cn = true}) =>
    LibraryCourseData(
      id: title,
      title: title,
      description: '',
      sourceLabel: 'B站',
      coverImage: '',
      level: 'B1',
      category: 'ted',
      progressPercent: 0,
      totalWords: 0,
      completedEpisodes: 0,
      totalEpisodes: 1,
      lastStudiedStr: '',
      rating: 4,
      episodes: <LibraryEpisodeItem>[_ep(en: en, cn: cn)],
    );

void main() {
  test('subtitle badge: 双语 / 仅英 / unknown', () {
    expect(videoCourseSubtitleBadge(_course('a')), '双语');
    expect(videoCourseSubtitleBadge(_course('a', cn: false)), '仅英');
    expect(videoCourseSubtitleBadge(_course('a', en: false, cn: false)), isNull);
  });

  testWidgets('video home: Pencil chrome, 随便逛, TED grid, callbacks', (
    WidgetTester tester,
  ) async {
    int files = 0;
    int search = 0;
    final List<String> browse = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(brightness: Brightness.dark),
        home: Scaffold(
          body: VideoHomeCategoriesView(
            courses: <LibraryCourseData>[
              _course('TED Talk: Power'),
              _course('Only EN', cn: false),
              _course('Airport Dialogue'),
            ],
            onOpenCourse: (_) {},
            onMore: (_) {},
            onSearch: () => search++,
            onOpenFiles: () => files++,
            onBrowseChannel: (VideoCasualBrowseChannel ch) =>
                browse.add(ch.name),
          ),
        ),
      ),
    );
    expect(find.text('VIP 磨耳朵精选'), findsNothing);
    expect(find.text('频道书架 ›'), findsNothing);
    expect(find.text('视频'), findsOneWidget);
    expect(find.text('精选'), findsOneWidget);
    expect(find.text('随便逛'), findsOneWidget);
    expect(find.text('B站'), findsOneWidget);
    expect(find.text('YouTube'), findsOneWidget);
    expect(find.text('美剧'), findsOneWidget);
    expect(find.text('TED / 演讲'), findsOneWidget);
    expect(find.text('口语实战'), findsOneWidget);
    expect(find.text('本地文件'), findsOneWidget);
    expect(find.text('双语'), findsWidgets);
    expect(find.text('仅英'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey<String>('video-home-files')));
    await tester.tap(find.byKey(const ValueKey<String>('video-home-search')));
    await tester.tap(
      find.byKey(const ValueKey<String>('video-home-browse-drama')),
    );
    expect(files, 1);
    expect(search, 1);
    expect(browse, <String>['drama']);
  });

  testWidgets('script book: CN labels, timestamps, CTAs, line actions', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(brightness: Brightness.dark),
        home: const ScriptBookScreen(
          lines: <PlayerSubtitleLine>[
            PlayerSubtitleLine(
              startTime: '',
              english: 'Hello storm',
              chinese: '你好风暴',
              startMs: 9000,
              endMs: 12000,
            ),
            PlayerSubtitleLine(
              startTime: '',
              english: 'Second line',
              chinese: '第二句',
              startMs: 12000,
              endMs: 15000,
            ),
          ],
        ),
      ),
    );
    expect(find.text('搜索台词'), findsOneWidget);
    expect(find.text('00:00:09'), findsOneWidget);
    expect(find.text('字幕词汇'), findsOneWidget);
    expect(find.text('导出 PDF'), findsOneWidget);
    expect(find.text('听写'), findsWidgets);
    expect(find.text('练习'), findsWidgets);
    await tester.enterText(
      find.byKey(const ValueKey<String>('script-search')),
      'second',
    );
    await tester.pump();
    expect(find.text('Hello storm'), findsNothing);
    expect(find.text('Second line'), findsOneWidget);
  });

  testWidgets('pdf preview: appendix + confirm CTA in Chinese', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(brightness: Brightness.dark),
        home: const PdfExportPreviewScreen(
          lines: <PdfExportLine>[
            PdfExportLine(english: 'Hello', chinese: '你好'),
          ],
          vocabAppendix: <SubtitleVocabEntry>[
            SubtitleVocabEntry(
              word: 'storm',
              count: 3,
              rank: 4000,
              gloss: '暴风雨',
              examTag: 'CET4',
              isNew: true,
            ),
          ],
        ),
      ),
    );
    expect(find.text('确认导出 PDF'), findsOneWidget);
    expect(find.text('调整'), findsOneWidget);
    expect(find.text('附录 · 字幕词汇（词频）'), findsOneWidget);
    expect(find.textContaining('storm · 出现3次'), findsOneWidget);
  });
}
