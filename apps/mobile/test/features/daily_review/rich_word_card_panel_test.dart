import 'package:common_learn_english/features/daily_review/domain/daily_review.dart';
import 'package:common_learn_english/features/daily_review/presentation/widgets/rich_word_card_panel.dart';
import 'package:common_learn_english/features/shared/data/word_pronunciation_service.dart';
import 'package:common_learn_english/features/shared/presentation/study_motion.dart';
import 'package:common_learn_english/features/words/domain/word_review_settings.dart';
import 'package:common_learn_english/features/words/presentation/word_review_settings_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/src/framework.dart' show Override;

class _RecognizeOnlySettings extends WordReviewSettingsNotifier {
  @override
  WordReviewSettings build() => const WordReviewSettings(
    enabledModes: <WordPracticeMode>[WordPracticeMode.recognize],
  );
}

Widget _wrap(Widget child, {required List<Override> overrides}) {
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      home: Scaffold(
        body: ListView(
          children: <Widget>[child],
        ),
      ),
    ),
  );
}

List<Override> _baseOverrides() => <Override>[
  wordPronunciationServiceProvider.overrideWithValue(
    WordPronunciationService(
      speakOverride: (_) async {},
      stopOverride: () async {},
    ),
  ),
  wordReviewSettingsProvider.overrideWith(_RecognizeOnlySettings.new),
];

void main() {
  testWidgets('Alice avoids false root associations and silent-e rules', (
    WidgetTester tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 1600);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const ReviewSource source = ReviewSource(
      key: 'entry:Alice:recognize',
      kind: ReviewKind.word,
      question: 'Alice',
      answer: '爱丽丝（人名）',
      english: 'Alice arrived.',
      chinese: '爱丽丝到了。',
      sourceLabel: '文章 · 阅读 · The Tale',
      episodeId: 'reading:tale-1',
    );

    await tester.pumpWidget(
      _wrap(
        RichWordCardPanel(
          source: source,
          revealed: true,
          answer: source.answer,
          speaking: false,
          onReveal: () {},
          onSpeakWord: () async {},
          onSpeakSentence: () async {},
          onSpeakText: (_) async {},
          onLaunchClip: () {},
          letterCase: 'sentence',
          cefr: 'B2',
          nextReviewLabel: '下次复习约 2 天后',
          shadowingStatLabel: '跟读场景 · 爱快英语',
        ),
        overrides: _baseOverrides(),
      ),
    );
    await tester.pump();

    await tester.drag(find.byType(StudySwipe), const Offset(-140, 0));
    await tester.pumpAndSettle();
    expect(tester.widget<TabBarView>(find.byType(TabBarView)).controller!.index, 1);
    await tester.drag(find.byType(StudySwipe), const Offset(140, 0));
    await tester.pumpAndSettle();
    expect(tester.widget<TabBarView>(find.byType(TabBarView)).controller!.index, 0);

    for (final index in [2, 3]) {
      final label = RichWordCardPanel.tabLabels[index];
      await tester.tap(find.byKey(Key('rich-word-tab-$label')));
      await tester.pumpAndSettle();
      expect(find.text(index == 2 ? '人名请结合人物和原句记忆。' : '人名的读音请以整词示范为准。'), findsOneWidget);
      expect(find.textContaining('alien'), findsNothing);
      expect(find.textContaining('Magic'), findsNothing);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('rich word card shows four tabs and reveal unlocks', (
    WidgetTester tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 1400);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    int reveals = 0;
    const ReviewSource source = ReviewSource(
      key: 'entry:perseverance:recognize',
      kind: ReviewKind.word,
      question: 'perseverance',
      answer: '毅力；坚持不懈',
      english: 'Success takes perseverance.',
      chinese: '成功需要坚持。',
      sourceLabel: '视频 · Demo · Ep1',
      episodeId: 'demo-ep1',
      time: '00:01:10',
      imageUrl: 'https://example.com/atlas.webp',
    );

    await tester.pumpWidget(
      _wrap(
        RichWordCardPanel(
          source: source,
          revealed: false,
          answer: source.answer,
          speaking: false,
          onReveal: () => reveals++,
          onSpeakWord: () async {},
          onSpeakSentence: () async {},
          onSpeakText: (_) async {},
          onLaunchClip: () {},
          letterCase: 'sentence',
        ),
        overrides: _baseOverrides(),
      ),
    );
    await tester.pump();

    expect(find.byKey(const Key('daily-review-reveal')), findsOneWidget);
    await tester.drag(find.byType(StudySwipe), const Offset(-140, 0));
    await tester.pumpAndSettle();
    expect(reveals, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('revealed rich card matches design shell and tab labels', (
    WidgetTester tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 1600);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const ReviewSource source = ReviewSource(
      key: 'entry:forest:recognize',
      kind: ReviewKind.word,
      question: 'forest',
      answer: '森林',
      english: 'He walked into the forest.',
      chinese: '他走进森林。',
      sourceLabel: '文章 · 阅读 · The Tale',
      episodeId: 'reading:tale-1',
    );

    await tester.pumpWidget(
      _wrap(
        RichWordCardPanel(
          source: source,
          revealed: true,
          answer: source.answer,
          speaking: false,
          onReveal: () {},
          onSpeakWord: () async {},
          onSpeakSentence: () async {},
          onSpeakText: (_) async {},
          onLaunchClip: () {},
          letterCase: 'sentence',
          cefr: 'B2',
          nextReviewLabel: '下次复习约 2 天后',
          shadowingStatLabel: '跟读场景 · 爱快英语',
        ),
        overrides: _baseOverrides(),
      ),
    );
    await tester.pump();

    expect(find.text('forest'), findsWidgets);
    expect(find.text('CEFR'), findsOneWidget);
    expect(find.text('B2'), findsOneWidget);
    expect(find.text('英 UK'), findsOneWidget);
    expect(find.text('美 US'), findsOneWidget);
    for (final String label in RichWordCardPanel.tabLabels) {
      expect(find.byKey(Key('rich-word-tab-$label')), findsOneWidget);
    }
    expect(find.text('记忆精讲'), findsOneWidget);
    expect(find.textContaining('爱快英语'), findsWidgets);
    expect(find.text('原句'), findsWidgets);
    expect(find.textContaining('来源'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('拼读 tab matches design modules', (WidgetTester tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 1800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const ReviewSource source = ReviewSource(
      key: 'entry:motivate:recognize',
      kind: ReviewKind.word,
      question: 'motivate',
      answer: 'v. 激励；激发；促进',
      english: 'Teachers motivate students.',
      chinese: '老师激励学生。',
      sourceLabel: '词书 · 高考核心',
    );

    await tester.pumpWidget(
      _wrap(
        RichWordCardPanel(
          source: source,
          revealed: true,
          answer: source.answer,
          speaking: false,
          ipa: "ˈməʊ.tɪ.veɪt",
          onReveal: () {},
          onSpeakWord: () async {},
          onSpeakSentence: () async {},
          onSpeakText: (_) async {},
          onLaunchClip: () {},
          onAssessPronunciation: () {},
          onSpellPractice: () {},
          letterCase: 'sentence',
          shadowingStatLabel: '上次得分 86分',
        ),
        overrides: _baseOverrides(),
      ),
    );
    await tester.pump();

    await tester.tap(find.byKey(const Key('rich-word-tab-拼读')));
    await tester.pumpAndSettle();

    expect(find.text('音节拼读'), findsOneWidget);
    expect(find.text('自然拼读规则'), findsOneWidget);
    expect(find.text('跟读打分'), findsOneWidget);
    expect(find.text('慢速朗读'), findsOneWidget);
    expect(find.text('拼写练习'), findsOneWidget);
    expect(find.textContaining('上次得分 86分'), findsOneWidget);
    expect(find.text('重音在第1音节'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
