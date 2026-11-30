import 'package:common_learn_english/features/player/data/dictation_queue_provider.dart';
import 'package:common_learn_english/features/player/presentation/player_mock_state.dart';
import 'package:common_learn_english/features/player/presentation/widgets/study_bottom_controls.dart';
import 'package:common_learn_english/features/player/presentation/widgets/study_dictation_tab.dart';
import 'package:common_learn_english/features/player/presentation/widgets/study_mode_tabs.dart';
import 'package:common_learn_english/features/player/domain/episode_word_cards.dart';
import 'package:common_learn_english/features/player/presentation/widgets/study_practice_tab.dart';
import 'package:common_learn_english/features/player/presentation/widgets/study_shadowing_tab.dart';
import 'package:common_learn_english/features/player/presentation/widgets/study_top_bar.dart';
import 'package:common_learn_english/features/player/presentation/widgets/study_word_cards_tab.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('StudyModeActiveHeader only appears off subtitles', (
    WidgetTester tester,
  ) async {
    StudyModeTab mode = StudyModeTab.subtitles;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (BuildContext context, StateSetter setState) {
            return Scaffold(
              body: Column(
                children: <Widget>[
                  StudyModeActiveHeader(
                    value: mode,
                    onBackToSubtitles: () =>
                        setState(() => mode = StudyModeTab.subtitles),
                  ),
                  TextButton(
                    onPressed: () =>
                        setState(() => mode = StudyModeTab.dictation),
                    child: const Text('open-dictation'),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
    expect(find.byKey(const Key('study-mode-back-subtitles')), findsNothing);

    await tester.tap(find.text('open-dictation'));
    await tester.pumpAndSettle();
    expect(find.text('听写'), findsOneWidget);
    expect(find.byKey(const Key('study-mode-back-subtitles')), findsOneWidget);

    await tester.tap(find.byKey(const Key('study-mode-back-subtitles')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('study-mode-back-subtitles')), findsNothing);
  });

  testWidgets('StudyModeTabs switches among study modes', (
    WidgetTester tester,
  ) async {
    StudyModeTab selected = StudyModeTab.subtitles;

    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (BuildContext context, StateSetter setState) {
            return Scaffold(
              body: StudyModeTabs(
                value: selected,
                onChanged: (StudyModeTab tab) {
                  setState(() => selected = tab);
                },
              ),
            );
          },
        ),
      ),
    );

    expect(find.text('字幕'), findsOneWidget);
    expect(find.text('跟读'), findsOneWidget);
    expect(find.text('数字人'), findsOneWidget);
    expect(find.text('听写'), findsOneWidget);
    expect(find.text('练习'), findsOneWidget);
    expect(find.text('背单词'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('study-tab-coach')));
    await tester.pumpAndSettle();
    expect(selected, StudyModeTab.coach);

    await tester.tap(find.byKey(const ValueKey<String>('study-tab-dictation')));
    await tester.pumpAndSettle();
    expect(selected, StudyModeTab.dictation);

    await tester.tap(find.byKey(const ValueKey<String>('study-tab-practice')));
    await tester.pumpAndSettle();
    expect(selected, StudyModeTab.practice);

    await tester.tap(find.byKey(const ValueKey<String>('study-tab-wordCards')));
    await tester.pumpAndSettle();
    expect(selected, StudyModeTab.wordCards);
  });

  testWidgets('AI English is disabled while subtitles are generating', (
    WidgetTester tester,
  ) async {
    var calls = 0;
    Future<void> showControls({required bool busy}) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StudyBottomControls(
            subtitleMode: '双语',
            speed: '1.0×',
            isPlaying: false,
            isLooping: false,
            position: Duration.zero,
            duration: const Duration(minutes: 1),
            onSelectSubtitleMode: (_) {},
            onCycleSpeed: () {},
            onTogglePlaying: () {},
            onOpenLoopSheet: () {},
            onOpenOralCoach: () {},
            onRerecognizeEnglish: () => calls++,
            englishSubtitleBusy: busy,
          ),
        ),
      ),
    );

    await showControls(busy: true);
    await tester.tap(find.text('英文生成中'), warnIfMissed: false);
    expect(calls, 0);
    await showControls(busy: false);
    await tester.tap(find.text('AI英文'));
    expect(calls, 1);
  });

  testWidgets('StudyBottomControls fires subtitle mode loop and oral coach', (
    WidgetTester tester,
  ) async {
    int loopTaps = 0;
    int oralCoachTaps = 0;
    int playTaps = 0;
    int locateTaps = 0;
    int rerecognizeEnTaps = 0;
    int rerecognizeZhTaps = 0;
    int mosaicTaps = 0;
    int episodeTestTaps = 0;
    int aiParseTaps = 0;
    bool mosaicEnabled = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StudyBottomControls(
            subtitleMode: '双语',
            speed: '1.0×',
            isPlaying: false,
            isLooping: false,
            position: const Duration(seconds: 5),
            duration: const Duration(minutes: 1, seconds: 36),
            onSelectSubtitleMode: (_) {},
            onCycleSpeed: () {},
            onTogglePlaying: () => playTaps += 1,
            onOpenLoopSheet: () => loopTaps += 1,
            onOpenOralCoach: () => oralCoachTaps += 1,
            onLocateCurrent: () => locateTaps += 1,
            onRerecognizeEnglish: () => rerecognizeEnTaps += 1,
            onRerecognizeChinese: () => rerecognizeZhTaps += 1,
            hardsubMosaicEnabled: mosaicEnabled,
            onToggleHardsubMosaic: (bool value) {
              mosaicTaps += 1;
              mosaicEnabled = value;
            },
            onEpisodeTest: () => episodeTestTaps += 1,
            onAiParse: () => aiParseTaps += 1,
          ),
        ),
      ),
    );

    expect(find.text('00:05 / 01:36'), findsOneWidget);
    expect(find.text('双语'), findsWidgets);
    expect(find.text('英语口语'), findsOneWidget);
    expect(find.text('AI英文'), findsOneWidget);
    expect(find.text('AI中文'), findsOneWidget);
    expect(find.text('遮'), findsOneWidget);
    expect(find.text('测'), findsOneWidget);
    expect(find.text('AI解析'), findsOneWidget);
    expect(find.text('定位当前'), findsNothing);
    expect(find.text('本集测试'), findsNothing);
    expect(find.text('倍速'), findsNothing);
    expect(find.text('超清'), findsNothing);
    expect(find.text('跟读'), findsNothing);
    expect(find.text('背单词'), findsNothing);

    await tester.tap(find.byKey(const ValueKey<String>('study-chip-loop')));
    await tester.tap(find.byKey(const ValueKey<String>('study-chip-oral-coach')));
    await tester.tap(find.byKey(const ValueKey<String>('study-chip-play')));
    await tester.tap(
      find.byKey(const ValueKey<String>('study-chip-locate-current')),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('study-chip-rerecognize-en')),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('study-chip-rerecognize-zh')),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('study-chip-hardsub-mosaic')),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('study-chip-episode-test')),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('study-chip-ai-parse')),
    );
    await tester.pump();

    expect(loopTaps, 1);
    expect(oralCoachTaps, 1);
    expect(playTaps, 1);
    expect(locateTaps, 1);
    expect(rerecognizeEnTaps, 1);
    expect(rerecognizeZhTaps, 1);
    expect(mosaicTaps, 1);
    expect(mosaicEnabled, isTrue);
    expect(episodeTestTaps, 1);
    expect(aiParseTaps, 1);
  });

  test('StudyBottomControls.nextSpeed cycles options', () {
    expect(StudyBottomControls.nextSpeed('0.5×'), '0.6×');
    expect(StudyBottomControls.nextSpeed('0.8×'), '0.9×');
    expect(StudyBottomControls.nextSpeed('2.0×'), '0.5×');
    expect(StudyBottomControls.nextSpeed('unknown'), '0.5×');
  });

  testWidgets('StudyTopBar shows title and actions', (WidgetTester tester) async {
    int backTaps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StudyTopBar(
            title: '慢速英语',
            onBack: () => backTaps += 1,
          ),
        ),
      ),
    );
    expect(find.text('慢速英语'), findsOneWidget);
    await tester.tap(find.byTooltip('返回'));
    expect(backTaps, 1);
  });

  testWidgets('StudyTopBar search icon and course mode in more menu', (
    WidgetTester tester,
  ) async {
    int searchTaps = 0;
    int courseTaps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StudyTopBar(
            title: '慢速英语',
            onBack: () {},
            onOpenSubtitleSearch: () => searchTaps += 1,
            onEnableCourseMode: () => courseTaps += 1,
          ),
        ),
      ),
    );
    expect(find.text('搜索句子或关键词…'), findsNothing);
    expect(find.byTooltip('开启课程学习模式'), findsNothing);
    await tester.tap(find.byKey(const ValueKey<String>('player-subtitle-search')));
    expect(searchTaps, 1);
    await tester.tap(find.byKey(const ValueKey<String>('player-top-more')));
    await tester.pumpAndSettle();
    expect(find.text('开启课程学习模式'), findsOneWidget);
    await tester.tap(find.text('开启课程学习模式'));
    await tester.pumpAndSettle();
    expect(courseTaps, 1);
  });

  testWidgets('shadow controls overlay the video edge on a small screen', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final LayerLink link = LayerLink();
    const videoKey = ValueKey<String>('video-target');
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(home: Scaffold(body: Column(children: <Widget>[
        CompositedTransformTarget(
          link: link,
          child: const SizedBox(key: videoKey, width: 320, height: 180),
        ),
        Expanded(child: StudyShadowingTab(
          toolbarLink: link,
          hasLine: true,
          line: const PlayerSubtitleLine(
            startTime: '00:00', english: 'Hello', chinese: '你好',
            startMs: 0, endMs: 1000,
          ),
        )),
      ]))),
    ));
    await tester.pumpAndSettle();
    final toolbar = find.byKey(
      const ValueKey<String>('study-shadowing-overlay-background'),
    );
    final Rect video = tester.getRect(find.byKey(videoKey));
    final Rect controls = tester.getRect(toolbar);
    expect(controls.bottom, closeTo(video.bottom, 1));
    expect(controls.height, lessThan(video.height / 2));
    expect(tester.getTopLeft(find.text('Hello')).dy,
        greaterThanOrEqualTo(controls.bottom));
    await tester.tap(find.byTooltip('跟读模式：看句读'));
    await tester.pumpAndSettle();
    expect(find.text('藏句读'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('StudyShadowingTab shows mic even without assessment target', (
    WidgetTester tester,
  ) async {
    const PlayerSubtitleLine line = PlayerSubtitleLine(
      startTime: '01:02',
      english: 'Hello world',
      chinese: '你好世界',
      startMs: 62000,
      endMs: 65000,
    );

    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: StudyShadowingTab(
              line: line,
              hasLine: true,
              unavailableReason: '视频时长暂不可用',
            ),
          ),
        ),
      ),
    );

    expect(find.text('Hello world'), findsOneWidget);
    expect(find.textContaining('仍可录音评分'), findsOneWidget);
    expect(find.byTooltip('播放我的录音'), findsOneWidget);
    final Size controls = tester.getSize(find.byKey(const ValueKey<String>('study-shadowing-control-row')));
    expect(controls.height, 48);
    expect(tester.getSize(find.byKey(const ValueKey<String>('study-shadowing-assess'))), const Size(44, 44));
    expect(
      find.byKey(const ValueKey<String>('study-shadowing-assess')),
      findsOneWidget,
    );
  });

  testWidgets('Hide mode masks English until peek', (WidgetTester tester) async {
    const PlayerSubtitleLine line = PlayerSubtitleLine(
      startTime: '01:02',
      english: 'Hello world',
      chinese: '你好世界',
      startMs: 62000,
      endMs: 65000,
    );

    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: StudyShadowingTab(
              line: line,
              hasLine: true,
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byTooltip('跟读模式：看句读'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('藏句读'));
    await tester.pumpAndSettle();

    expect(find.text('······'), findsOneWidget);
    expect(find.text('Hello world'), findsNothing);
    expect(find.text('你好世界'), findsNothing);

    await tester.tap(find.byKey(const ValueKey<String>('study-shadowing-peek')));
    await tester.pumpAndSettle();
    expect(find.text('Hello world'), findsOneWidget);
    expect(find.text('你好世界'), findsOneWidget);
  });

  testWidgets('StudyDictationTab can add to queue and mark difficult', (
    WidgetTester tester,
  ) async {
    int addTaps = 0;
    int hardTaps = 0;
    const PlayerSubtitleLine line = PlayerSubtitleLine(
      startTime: '00:10',
      english: 'We checked in',
      chinese: '我们办了入住',
      startMs: 10000,
      endMs: 12000,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StudyDictationTab(
            line: line,
            hasLine: true,
            onPrevious: () {},
            onNext: () {},
            onAddToQueue: () => addTaps += 1,
            onMarkDifficult: () => hardTaps += 1,
          ),
        ),
      ),
    );

    expect(find.text('显示提示'), findsOneWidget);
    expect(find.text('提交'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('dictation-add-queue')));
    await tester.tap(
      find.byKey(const ValueKey<String>('dictation-mark-difficult')),
    );
    expect(addTaps, 1);
    expect(hardTaps, 1);
  });

  testWidgets('StudyPracticeTab builds a multi-question session', (
    WidgetTester tester,
  ) async {
    final List<PlayerSubtitleLine> lines = <PlayerSubtitleLine>[
      const PlayerSubtitleLine(
        startTime: '00:00',
        english: 'We have just checked in and now we need to go',
        chinese: '我们刚办完入住',
        startMs: 0,
        endMs: 4000,
      ),
      const PlayerSubtitleLine(
        startTime: '00:04',
        english: 'So lets take the lift downstairs carefully',
        chinese: '那咱们坐电梯',
        startMs: 4000,
        endMs: 8000,
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StudyPracticeTab(
            lines: lines,
            activeIndex: 0,
            onCollectWord: (_) {},
          ),
        ),
      ),
    );

    expect(find.text('检查答案'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('dictation-play-audio')), findsNothing);
  });

  test('DictationQueueItem.buildId is stable', () {
    final String id = DictationQueueItem.buildId(
      episodeId: 'ep1',
      startMs: 1200,
      endMs: 3400,
      english: 'hello',
    );
    expect(id, contains('ep1'));
    expect(id, contains('1200'));
  });

  testWidgets('StudyWordCardsTab filters kinds and jumps', (
    WidgetTester tester,
  ) async {
    EpisodeWordCard? jumped;
    final List<EpisodeWordCard> cards = <EpisodeWordCard>[
      const EpisodeWordCard(
        id: '1',
        text: 'lift',
        kind: EpisodeCardKind.word,
        favorited: true,
        source: 'favorite',
        meaningCn: '电梯',
        exampleEn: 'So this is the lift',
        time: '00:24',
        startMs: 24000,
      ),
      const EpisodeWordCard(
        id: '2',
        text: 'luggage trolley',
        kind: EpisodeCardKind.phrase,
        favorited: false,
        source: 'suggested',
        exampleEn: 'This is a luggage trolley',
        time: '00:06',
        startMs: 6000,
      ),
    ];

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: StudyWordCardsTab(
              cards: cards,
              onJumpToCard: (EpisodeWordCard card) => jumped = card,
            ),
          ),
        ),
      ),
    );

    expect(find.text('lift'), findsOneWidget);
    expect(find.text('luggage trolley'), findsOneWidget);

    await tester.tap(find.text('短语 1'));
    await tester.pumpAndSettle();
    expect(find.text('lift'), findsNothing);
    expect(find.text('luggage trolley'), findsOneWidget);

    await tester.tap(find.text('luggage trolley'));
    expect(jumped?.text, 'luggage trolley');
  });
}
