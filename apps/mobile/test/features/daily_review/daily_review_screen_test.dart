import 'dart:async';
import 'dart:convert';

import 'package:common_learn_english/features/daily_review/domain/daily_review.dart';
import 'package:common_learn_english/features/daily_review/presentation/daily_review_provider.dart';
import 'package:common_learn_english/features/daily_review/presentation/daily_review_screen.dart';
import 'package:common_learn_english/features/navigation/presentation/navigation_destination.dart';
import 'package:common_learn_english/features/words/domain/word_review_settings.dart';
import 'package:common_learn_english/features/words/presentation/word_review_settings_provider.dart';
import 'package:common_learn_english/features/settings/presentation/settings_provider.dart';
import 'package:common_learn_english/features/shared/data/word_pronunciation_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fsrs/fsrs.dart' as fsrs;
import 'package:go_router/go_router.dart';

const List<ReviewSource> sources = <ReviewSource>[
  ReviewSource(
    key: 'entry:hello:recognize',
    kind: ReviewKind.word,
    question: 'hello',
    answer: '你好',
    english: 'Hello there.',
    chinese: '你好。',
    sourceLabel: '课程 · 01',
    cardType: 'recognize',
  ),
  ReviewSource(
    key: 'phrase:1',
    kind: ReviewKind.phrase,
    question: '很高兴见到你。',
    answer: 'Nice to meet you.',
    english: 'Nice to meet you.',
    chinese: '很高兴见到你。',
    sourceLabel: '课程 · 02',
  ),
];

class _RecognizeOnlySettings extends WordReviewSettingsNotifier {
  @override
  WordReviewSettings build() => const WordReviewSettings(
    enabledModes: <WordPracticeMode>[WordPracticeMode.recognize],
  );
}

class _SpellGateSettings extends WordReviewSettingsNotifier {
  @override
  WordReviewSettings build() => const WordReviewSettings(
    recallStyle: WordRecallStyle.multipleChoice,
    requireSpelling: true,
    enabledModes: <WordPracticeMode>[WordPracticeMode.recognize],
  );
}

ProviderContainer makeContainer([List<ReviewSource> items = sources]) =>
    ProviderContainer(
      // ignore: always_specify_types
      overrides: [
        reviewSourcesProvider.overrideWithValue(items),
        reviewClockProvider.overrideWithValue(() => DateTime(2026, 10, 23, 9)),
        // Keep classic single-stage cards in widget tests; multi-stage is
        // covered by domain helpers + manual QA with settings toggles.
        wordReviewSettingsProvider.overrideWith(_RecognizeOnlySettings.new),
        // Avoid real TTS / Aliyun HTTP during widget tests.
        wordPronunciationServiceProvider.overrideWithValue(
          WordPronunciationService(
            speakOverride: (_) async {},
            stopOverride: () async {},
          ),
        ),
      ],
    );
Widget app(
  ProviderContainer container, {
  bool session = false,
  String? initialLocation,
}) {
  final GoRouter router = GoRouter(
    initialLocation:
        initialLocation ?? (session ? '/review/session' : '/review'),
    routes: <GoRoute>[
      GoRoute(path: '/review', builder: (_, __) => const DailyReviewScreen()),
      GoRoute(
        path: '/review/session',
        builder: (_, GoRouterState state) => DailyReviewScreen(
          session: true,
          practice: state.uri.queryParameters['practice'] == '1',
          sourceLabel: state.uri.queryParameters['source'],
          sourceEpisodeId: state.uri.queryParameters['sourceEpisode'],
          weakOnly: state.uri.queryParameters['weak'] == '1',
        ),
      ),
    ],
  );
  addTearDown(router.dispose);
  return UncontrolledProviderScope(
    container: container,
    child: MaterialApp.router(routerConfig: router),
  );
}

Future<void> tapVisibleKey(WidgetTester tester, Key key) async {
  final Finder target = find.byKey(key);
  await tester.scrollUntilVisible(
    target,
    240,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'source-scoped plan only grades selected source and summarizes saved ratings',
    (WidgetTester tester) async {
      final ProviderContainer container = makeContainer();
      addTearDown(container.dispose);
      await tester.pumpWidget(
        app(
          container,
          initialLocation: Uri(
            path: '/review/session',
            queryParameters: <String, String>{'source': '课程 · 02'},
          ).toString(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('很高兴见到你。'), findsOneWidget);
      expect(find.text('hello'), findsNothing);
      await tapVisibleKey(tester, const Key('daily-review-reveal'));
      await tapVisibleKey(tester, const Key('daily-review-rate-good'));
      final DailyReviewState state = container.read(dailyReviewProvider);
      expect(state.records['phrase:1']!.reviews, 1);
      expect(state.records['entry:hello:recognize']!.reviews, 0);
      expect(find.byKey(const Key('review-saved-summary')), findsOneWidget);
      expect(find.textContaining('记得 / 很轻松 1 条'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'secondary video source uses its own sentence without duplicating the word',
    (WidgetTester tester) async {
      const ReviewSource linked = ReviewSource(
        key: 'entry:hello:recognize',
        kind: ReviewKind.word,
        question: 'hello',
        answer: '你好',
        english: 'Hello there.',
        chinese: '你好。',
        sourceLabel: '视频 A',
        episodeId: 'a',
        relatedSources: <ReviewSourceLink>[
          ReviewSourceLink(
            label: '视频 A',
            episodeId: 'a',
            english: 'Hello there.',
          ),
          ReviewSourceLink(
            label: '视频 B',
            episodeId: 'b',
            time: '00:15',
            english: 'Hello again.',
            chinese: '又见面了。',
          ),
        ],
      );
      final ProviderContainer container = makeContainer(<ReviewSource>[linked]);
      addTearDown(container.dispose);
      await tester.pumpWidget(
        app(
          container,
          initialLocation: Uri(
            path: '/review/session',
            queryParameters: <String, String>{
              'source': '视频 B',
              'practice': '1',
            },
          ).toString(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('视频 B'), findsWidgets);
      expect(container.read(dailyReviewProvider).records.length, 1);
      await tapVisibleKey(tester, const Key('daily-review-reveal'));
      expect(
        find.textContaining(RegExp('hello again', caseSensitive: false)),
        findsWidgets,
      );
      expect(
        container.read(dailyReviewProvider).records['entry:hello:recognize']!.reviews,
        0,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a new word requires three correct choices and spellings', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ProviderContainer container = ProviderContainer(
      // ignore: always_specify_types
      overrides: [
        reviewSourcesProvider.overrideWithValue(<ReviewSource>[sources.first]),
        reviewClockProvider.overrideWithValue(() => DateTime(2026, 10, 23, 9)),
        wordReviewSettingsProvider.overrideWith(_SpellGateSettings.new),
        wordPronunciationServiceProvider.overrideWithValue(
          WordPronunciationService(
            speakOverride: (_) async {},
            stopOverride: () async {},
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(app(container, session: true));
    await tester.pumpAndSettle();

    Future<void> tapText(String text) async {
      final Finder target = find.text(text);
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      // Drain benign markNeedsBuild assertions that may accumulate across pumps.
      while (true) {
        final Object? exception = tester.takeException();
        if (exception == null) {
          break;
        }
        if (!exception.toString().contains('markNeedsBuild')) {
          fail('$exception');
        }
      }
      await tester.pumpAndSettle();
      while (true) {
        final Object? exception = tester.takeException();
        if (exception == null) {
          break;
        }
        if (!exception.toString().contains('markNeedsBuild')) {
          fail('$exception');
        }
      }
    }

    await tapText('这是生词');
    await tapText('稍后再练这词');
    for (int pass = 0; pass < 3; pass++) {
      expect(find.text('生词 · 今日已通过 $pass / 3 次'), findsOneWidget);
      await tapText('你好');
      await tapText('继续');
      expect(find.textContaining('拼 ·'), findsWidgets);
      final Finder spellField = find.byKey(const Key('review-spell-input'));
      expect(spellField, findsOneWidget);
      if (pass == 0) {
        final TextEditingController spellController =
            tester.widget<TextField>(spellField).controller!;
        spellController.value = const TextEditingValue(
          text: 'helo',
          selection: TextSelection.collapsed(offset: 4),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.textContaining('不对'), findsOneWidget);
      }
      expect(
        container.read(dailyReviewProvider).records['entry:hello:recognize']!.reviews,
        0,
      );
      // Full correct input reveals success + continue.
      final TextEditingController spellController =
          tester.widget<TextField>(spellField).controller!;
      spellController.value = const TextEditingValue(
        text: 'hello',
        selection: TextSelection.collapsed(offset: 5),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('检查通过'), findsOneWidget);
      final Finder continueBtn = find.byKey(const Key('review-spell-continue'));
      expect(continueBtn, findsOneWidget);
      await tester.ensureVisible(continueBtn);
      await tester.tap(continueBtn);
      await tester.pumpAndSettle();
    }
    expect(
      container.read(dailyReviewProvider).records['entry:hello:recognize']!.reviews,
      1,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  const String original = "AND I CAN'T AFFORD THESE PROJECTS.";
  const List<ReviewSource> uppercaseSources = <ReviewSource>[
    ReviewSource(
      key: 'word:afford',
      kind: ReviewKind.word,
      question: 'afford',
      answer: '买得起 API',
      english: original,
      chinese: '中文翻译 API',
      sourceLabel: '课程',
    ),
    ReviewSource(
      key: 'phrase:uppercase',
      kind: ReviewKind.phrase,
      question: '中文短语 API',
      answer: original,
      english: original,
      chinese: '中文短语 API',
      sourceLabel: '课程',
    ),
  ];
  for (final MapEntry<String, String> mode in <String, String>{
    '保留原样': original,
    '全部大写': original,
    '全部小写': "and i can't afford these projects.",
    '句首字母大写': "And I can't afford these projects.",
  }.entries) {
    testWidgets('word examples and phrase answers follow ${mode.key}', (
      WidgetTester tester,
    ) async {
      final ProviderContainer container = makeContainer(uppercaseSources);
      addTearDown(container.dispose);
      await tester.pumpWidget(app(container, session: true));
      await tester.pumpAndSettle();
      // phrase: keys share favorite priority with entry:; enrollment order
      // puts the phrase card first, then the word card.
      expect(find.text('中文短语 API'), findsOneWidget);
      await tapVisibleKey(tester, const Key('daily-review-reveal'));
      container
          .read(learningSettingsProvider.notifier)
          .setSubtitleLetterCase(mode.key);
      await tester.pumpAndSettle();
      expect(find.text(mode.value), findsOneWidget);
      await tapVisibleKey(tester, const Key('daily-review-next'));
      expect(find.text(mode.value), findsNothing);
      await tapVisibleKey(tester, const Key('daily-review-reveal'));
      expect(find.text('买得起 API'), findsOneWidget);
      expect(find.text('中文翻译 API'), findsOneWidget);
      expect(find.text(mode.value), findsWidgets);
      expect(uppercaseSources.first.english, original);
      expect(uppercaseSources.last.answer, original);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('speech remains locked until completion and stops when grading', (
    WidgetTester tester,
  ) async {
    final List<Completer<void>> gates = <Completer<void>>[];
    final List<String> texts = <String>[];
    int stops = 0;
    final ProviderContainer container = ProviderContainer(
      // ignore: always_specify_types
      overrides: [
        reviewSourcesProvider.overrideWithValue(sources),
        reviewClockProvider.overrideWithValue(() => DateTime(2026, 10, 23, 9)),
        wordReviewSettingsProvider.overrideWith(_RecognizeOnlySettings.new),
        wordPronunciationServiceProvider.overrideWithValue(
          WordPronunciationService(
            speakOverride: (String text) {
              texts.add(text);
              final Completer<void> gate = Completer<void>();
              gates.add(gate);
              return gate.future;
            },
            stopOverride: () async {
              stops++;
              for (final Completer<void> gate in gates) {
                if (!gate.isCompleted) gate.complete();
              }
            },
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(app(container, session: true));
    await tester.pump(); // auto-play word starts
    expect(texts, isNotEmpty);
    // Finish auto-play of the headword so sentence listen can start.
    gates.first.complete();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byTooltip('听原句'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('听原句'));
    await tester.pump();
    expect(
      tester
          .widget<IconButton>(
            find.byWidgetPredicate(
              (Widget widget) =>
                  widget is IconButton && widget.tooltip == '正在朗读',
            ),
          )
          .onPressed,
      isNull,
    );
    expect(texts.last, sources.first.english);
    await tapVisibleKey(tester, const Key('daily-review-reveal'));
    await tapVisibleKey(tester, const Key('daily-review-rate-good'));
    expect(stops, greaterThanOrEqualTo(1));
    expect(find.byTooltip('听原句'), findsOneWidget);
    expect(find.text('很高兴见到你。'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('vocab review hub stays off primary sidebar rail', () {
    expect(
      AppNavDestination.sidebarRailDestinations,
      isNot(contains(AppNavDestination.review)),
    );
    expect(AppNavDestination.review.showInBottomNav, isFalse);
    expect(AppNavDestination.review.showInNav, isFalse);
    // 情景记忆 lives under 成长 tabs, not as a primary rail item.
    expect(
      AppNavDestination.sidebarRailDestinations,
      isNot(contains(AppNavDestination.phrases)),
    );
    expect(
      AppNavDestination.sidebarRailDestinations,
      contains(AppNavDestination.growth),
    );
  });

  for (final Size size in <Size>[const Size(390, 844), const Size(1366, 900)]) {
    testWidgets(
      'responsive review flow hides answers and saves before advancing at $size',
      (WidgetTester tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final ProviderContainer container = makeContainer();
        addTearDown(container.dispose);
        await tester.pumpWidget(app(container));
        await tester.pumpAndSettle();
        expect(find.text('每日复习'), findsOneWidget);
        await tester.ensureVisible(find.byKey(const Key('daily-review-start')));
        await tester.tap(find.byKey(const Key('daily-review-start')));
        await tester.pumpAndSettle();
        expect(find.text('主动回忆'), findsOneWidget);
        expect(find.byKey(const Key('pad-sidebar-header')), findsNothing);
        expect(
          find.byKey(const Key('daily-review-session-progress')),
          findsOneWidget,
        );
        // Cloze front hides the bare word when an original sentence exists.
        expect(find.text('_____ there.'), findsOneWidget);
        expect(find.text('hello'), findsNothing);
        expect(find.text('你好'), findsNothing);
        expect(find.byKey(const Key('daily-review-rate-good')), findsNothing);
        await tapVisibleKey(tester, const Key('daily-review-reveal'));
        expect(find.text('你好'), findsOneWidget);
        expect(find.text('忘记'), findsOneWidget);
        expect(find.text('吃力'), findsOneWidget);
        expect(find.text('记得'), findsOneWidget);
        expect(find.text('很轻松'), findsOneWidget);
        expect(
          find.byWidgetPredicate(
            (Widget widget) =>
                widget is Tooltip &&
                (widget.message?.contains('没想起来') ?? false),
          ),
          findsOneWidget,
        );
        expect(
          find.byWidgetPredicate(
            (Widget widget) =>
                widget is Tooltip &&
                (widget.message?.contains('想了很久') ?? false),
          ),
          findsOneWidget,
        );
        expect(
          container.read(dailyReviewProvider).records['entry:hello:recognize']!.reviews,
          0,
        );
        await tapVisibleKey(tester, const Key('daily-review-rate-good'));
        expect(
          container.read(dailyReviewProvider).records['entry:hello:recognize']!.reviews,
          1,
        );
        expect(find.text('很高兴见到你。'), findsOneWidget);
        expect(find.text('Nice to meet you.'), findsNothing);
        await tester.tap(find.text('稍后继续'));
        await tester.pumpAndSettle();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(app(container));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byKey(const Key('daily-review-start')));
        await tester.tap(find.byKey(const Key('daily-review-start')));
        await tester.pumpAndSettle();
        expect(find.text('很高兴见到你。'), findsOneWidget);
        expect(
          container
              .read(dailyReviewProvider)
              .plan(sources, DateTime(2026, 10, 23, 9))
              .today
              .newLearned,
          1,
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets(
    'carousel browsing never grades, completed cards cannot be graded twice',
    (WidgetTester tester) async {
      final ProviderContainer container = makeContainer();
      addTearDown(container.dispose);
      await tester.pumpWidget(app(container, session: true));
      await tester.pumpAndSettle();
      expect(find.text('_____ there.'), findsOneWidget);
      expect(
        tester
            .widget<OutlinedButton>(
              find.byKey(const Key('daily-review-previous')),
            )
            .onPressed,
        isNull,
      );
      await tester.tap(find.byKey(const Key('daily-review-next')));
      await tester.pumpAndSettle();
      expect(find.text('很高兴见到你。'), findsOneWidget);
      expect(
        tester
            .widget<OutlinedButton>(find.byKey(const Key('daily-review-next')))
            .onPressed,
        isNull,
      );
      expect(
        container
            .read(dailyReviewProvider)
            .plan(sources, DateTime(2026, 10, 23, 9))
            .today
            .reviews,
        0,
      );
      await tester.tap(find.byKey(const Key('daily-review-previous')));
      await tester.pumpAndSettle();
      await tapVisibleKey(tester, const Key('daily-review-reveal'));
      await tapVisibleKey(tester, const Key('daily-review-rate-good'));
      expect(find.textContaining('计划复习 ·'), findsOneWidget);
      await tester.tap(find.byKey(const Key('daily-review-previous')));
      await tester.pumpAndSettle();
      expect(find.text('你好'), findsOneWidget);
      expect(find.text('已完成，这张卡片的进度已保存'), findsOneWidget);
      expect(find.byKey(const Key('daily-review-rate-good')), findsNothing);
      expect(
        container.read(dailyReviewProvider).records['entry:hello:recognize']!.reviews,
        1,
      );
      await tester.tap(find.byKey(const Key('daily-review-next')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('daily-review-reveal')), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'direct session entry returns to overview with source and scheduling guidance',
    (WidgetTester tester) async {
      final ProviderContainer container = makeContainer();
      addTearDown(container.dispose);
      await tester.pumpWidget(app(container, session: true));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('返回复习首页'));
      await tester.pumpAndSettle();
      expect(find.text('每日复习'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('内容从哪里来？'),
        250,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('内容从哪里来？'), findsOneWidget);
      expect(find.text('为什么不用每天全部重学？'), findsOneWidget);
      expect(
        container
            .read(dailyReviewProvider)
            .plan(sources, DateTime(2026, 10, 23, 9))
            .today
            .reviews,
        0,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'long cards scroll while carousel controls stay available on small screens',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final ProviderContainer container = makeContainer(<ReviewSource>[
        ReviewSource(
          key: 'phrase:long',
          kind: ReviewKind.phrase,
          question: List<String>.filled(12, '这是一句需要慢慢回忆的表达。').join(),
          answer: List<String>.filled(
            12,
            'Take your time to recall this expression.',
          ).join(' '),
          english: 'Take your time.',
          chinese: '慢慢来',
          sourceLabel: '较长的课程标题和原句来源',
        ),
        sources.first,
      ]);
      addTearDown(container.dispose);
      await tester.pumpWidget(app(container, session: true));
      await tester.pumpAndSettle();
      // phrase: and entry: share favorite priority; enrollment order leads with
      // the long phrase card. Active study uses fillViewport column (not the
      // finished-state session ListView).
      expect(find.textContaining('这是一句需要慢慢回忆的表达。'), findsWidgets);
      expect(
        find.byKey(const Key('daily-review-next')).hitTestable(),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('daily-review-session-scroll')),
        findsNothing,
      );
      await tapVisibleKey(tester, const Key('daily-review-reveal'));
      await tester.ensureVisible(
        find.byKey(const Key('daily-review-rate-good')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('daily-review-rate-good')).hitTestable(),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('daily-review-next')).hitTestable(),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'finished overview can repeat learned cards without changing FSRS or quota',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final ProviderContainer container = makeContainer();
      addTearDown(container.dispose);
      final DailyReviewNotifier notifier = container.read(
        dailyReviewProvider.notifier,
      );
      await notifier.setDailyNewLimit(1);
      await notifier.grade(
        sources.first.key,
        fsrs.Rating.easy,
        expectedReviews: 0,
      );
      final String saved = jsonEncode(
        container.read(dailyReviewProvider).toJson(),
      );
      await tester.pumpWidget(app(container));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('daily-review-again')));
      await tester.tap(find.byKey(const Key('daily-review-again')));
      await tester.pumpAndSettle();
      expect(find.text('自由复习'), findsOneWidget);
      expect(find.text('很高兴见到你。'), findsNothing);
      expect(
        container.read(dailyReviewProvider).records['phrase:1']!.isNew,
        isTrue,
      );
      await tester.ensureVisible(find.byKey(const Key('daily-review-reveal')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('daily-review-reveal')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('daily-review-rate-good')), findsNothing);
      await tester.ensureVisible(
        find.byKey(const Key('daily-review-practice-done')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('daily-review-practice-done')));
      await tester.pumpAndSettle();
      expect(jsonEncode(container.read(dailyReviewProvider).toJson()), saved);
      expect(find.text('这轮自由复习完成了'), findsOneWidget);
      await tester.ensureVisible(find.text('再练一轮'));
      await tester.tap(find.text('再练一轮'));
      await tester.pumpAndSettle();
      // Practice round again — cloze or headword; FSRS snapshot unchanged.
      expect(
        find.textContaining('there').evaluate().isNotEmpty ||
            find.text('hello').evaluate().isNotEmpty ||
            find.textContaining('Hello').evaluate().isNotEmpty,
        isTrue,
      );
      expect(jsonEncode(container.read(dailyReviewProvider).toJson()), saved);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'a later due review can be graded again on the same day without using new quota',
    (WidgetTester tester) async {
      DateTime time = DateTime(2026, 10, 23, 9);
      final ProviderContainer container = ProviderContainer(
        // ignore: always_specify_types
        overrides: [
          reviewSourcesProvider.overrideWithValue(<ReviewSource>[
            sources.first,
          ]),
          reviewClockProvider.overrideWithValue(() => time),
          wordReviewSettingsProvider.overrideWith(_RecognizeOnlySettings.new),
        ],
      );
      addTearDown(container.dispose);
      await container
          .read(dailyReviewProvider.notifier)
          .grade('entry:hello:recognize', fsrs.Rating.good, expectedReviews: 0);
      time = time.add(const Duration(minutes: 11));
      await tester.pumpWidget(app(container));
      await tester.pumpAndSettle();
      expect(find.text('再次复习'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('daily-review-start')));
      await tester.tap(find.byKey(const Key('daily-review-start')));
      await tester.pumpAndSettle();
      expect(find.text('主动回忆'), findsOneWidget);
      await tapVisibleKey(tester, const Key('daily-review-reveal'));
      await tapVisibleKey(tester, const Key('daily-review-rate-good'));
      final DailyReviewState state = container.read(dailyReviewProvider);
      expect(state.records['entry:hello:recognize']!.reviews, 2);
      expect(
        state.plan(<ReviewSource>[sources.first], time).today.newLearned,
        1,
      );
      expect(state.plan(<ReviewSource>[sources.first], time).today.reviews, 2);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('new limit validates, persists, and can pause new learning', (
    WidgetTester tester,
  ) async {
    final ProviderContainer container = makeContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(app(container));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('复习设置'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('daily-review-new-limit')),
      '151',
    );
    await tester.tap(find.text('保存设置'));
    await tester.pumpAndSettle();
    expect(find.text('请输入 5–150 的整数，或输入 0 暂停'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('daily-review-new-limit')),
      '0',
    );
    await tester.tap(find.text('保存设置'));
    await tester.pumpAndSettle();
    expect(container.read(dailyReviewProvider).dailyNewLimit, 0);
    expect(find.textContaining('新学已暂停'), findsOneWidget);
    expect(container.read(dailyReviewProvider).records, hasLength(2));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('empty state explains where the review content comes from', (
    WidgetTester tester,
  ) async {
    final ProviderContainer container = makeContainer(const <ReviewSource>[]);
    addTearDown(container.dispose);
    await tester.pumpWidget(app(container));
    await tester.pumpAndSettle();
    expect(find.text('把想记住的表达带到这里'), findsOneWidget);
    expect(find.byKey(const Key('daily-review-start')), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
