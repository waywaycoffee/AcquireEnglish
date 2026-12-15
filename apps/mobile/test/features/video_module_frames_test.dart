import 'package:common_learn_english/features/library/presentation/library_mock_data.dart';
import 'package:common_learn_english/features/library/presentation/widgets/video_home_categories_view.dart';
import 'package:common_learn_english/features/player/domain/subtitle_vocab_freq.dart';
import 'package:common_learn_english/features/player/presentation/pdf_export_preview_screen.dart';
import 'package:common_learn_english/features/player/presentation/player_mock_state.dart';
import 'package:common_learn_english/features/player/presentation/script_book_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

LibraryEpisodeItem _ep({
  required String title,
  required bool en,
  required bool cn,
}) => LibraryEpisodeItem(
  id: 'e1',
  numberStr: '1',
  title: title,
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
      episodes: <LibraryEpisodeItem>[_ep(title: title, en: en, cn: cn)],
    );

void main() {
  test('subtitle badge: 双语 / 仅英 / unknown', () {
    expect(videoCourseSubtitleBadge(_course('a')), '双语');
    expect(videoCourseSubtitleBadge(_course('a', cn: false)), '仅英');
    expect(
      videoCourseSubtitleBadge(_course('a', en: false, cn: false)),
      isNull,
    );
  });

  testWidgets('video home: channel bar, chrome, no top VIP entries', (
    WidgetTester tester,
  ) async {
    int files = 0;
    String? openedChannel;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: ThemeData(brightness: Brightness.dark),
          home: Scaffold(
            body: VideoHomeCategoriesView(
              courses: <LibraryCourseData>[
                _course('TED Talk: Power'),
                _course('Only EN', cn: false),
              ],
              onOpenCourse: (_) {},
              onMore: (_) {},
              onSearch: () {},
              onOpenFiles: () => files++,
              onOpenChannel: (String id) => openedChannel = id,
            ),
          ),
        ),
      ),
    );
    // Top 趣配音 / 磨耳朵 cards are gone; channels live in the rail bar.
    expect(find.text('趣配音'), findsNothing);
    expect(find.text('VIP 磨耳朵'), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('video-home-vip-entry')),
      findsNothing,
    );
    expect(find.text('B站'), findsNothing);
    expect(find.text('油管'), findsNothing);
    expect(find.text('全英'), findsNothing);
    expect(find.text('频道书架'), findsNothing);
    expect(find.text('今日'), findsOneWidget);
    expect(find.text('美剧片单'), findsOneWidget);
    expect(find.text('配音'), findsOneWidget);
    expect(find.text('磨耳朵'), findsOneWidget);
    expect(find.text('本地视频'), findsOneWidget);
    expect(find.text('搜索视频'), findsOneWidget);
    await tester.tap(find.text('本地视频'));
    await tester.pump();
    await tester.tap(find.text('磨耳朵'));
    await tester.pump();
    expect(files, 1);
    expect(openedChannel, 'ear');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 20));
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
    expect(
      find.textContaining('Hello storm', findRichText: true),
      findsNothing,
    );
    expect(
      find.textContaining('Second line', findRichText: true),
      findsOneWidget,
    );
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
    expect(
      find.byKey(const ValueKey<String>('pdf-confirm-export')),
      findsOneWidget,
    );
    expect(find.text('调整'), findsOneWidget);
    expect(find.text('附录 · 字幕词汇（词频）'), findsOneWidget);
    expect(find.textContaining('storm · 出现3次'), findsOneWidget);
  });
}
