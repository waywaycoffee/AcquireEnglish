import 'package:common_learn_english/features/daily_review/domain/daily_review.dart';
import 'package:common_learn_english/features/daily_review/presentation/widgets/rich_word_card_panel.dart';
import 'package:common_learn_english/features/shared/data/word_pronunciation_service.dart';
import 'package:common_learn_english/features/words/presentation/word_review_settings_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'daily_review_screen_test.dart';

void main() {
  testWidgets('rich word card shows four tabs and reveal unlocks', (
    WidgetTester tester,
  ) async {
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
      ProviderScope(
        overrides: <Override>[
          wordPronunciationServiceProvider.overrideWithValue(
            WordPronunciationService(
              speakOverride: (_) async {},
              stopOverride: () async {},
            ),
          ),
          wordReviewSettingsProvider.overrideWith(_RecognizeOnlySettings.new),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: RichWordCardPanel(
              source: source,
              revealed: false,
              answer: source.answer,
              speaking: false,
              onReveal: () {},
              onSpeakWord: () async {},
              onSpeakSentence: () async {},
              onSpeakText: (_) async {},
              onLaunchClip: () {},
              letterCase: 'sentence',
            ),
          ),
        ),
      ),
    );

    for (final String label in RichWordCardPanel.tabLabels) {
      expect(find.textContaining(label), findsOneWidget);
    }
    expect(find.byKey(const Key('daily-review-reveal')), findsOneWidget);
  });

  testWidgets('revealed rich card shows encounter strip labels', (
    WidgetTester tester,
  ) async {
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
      ProviderScope(
        overrides: <Override>[
          wordPronunciationServiceProvider.overrideWithValue(
            WordPronunciationService(
              speakOverride: (_) async {},
              stopOverride: () async {},
            ),
          ),
          wordReviewSettingsProvider.overrideWith(_RecognizeOnlySettings.new),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: RichWordCardPanel(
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
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('原句'), findsWidgets);
    expect(find.text('来源'), findsWidgets);
    expect(find.textContaining('爱快英语'), findsWidgets);
  });
}