import 'package:common_learn_english/features/player/presentation/player_mock_state.dart';
import 'package:common_learn_english/features/player/presentation/widgets/player_subtitle_list.dart';
import 'package:common_learn_english/features/shared/presentation/pad/app_design_tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('subtitle rows expose 听写 and 练习 hooks', (
    WidgetTester tester,
  ) async {
    AppDesignTokens.brightness = Brightness.dark;
    int? dictation;
    int? practice;
    const List<PlayerSubtitleLine> lines = <PlayerSubtitleLine>[
      PlayerSubtitleLine(
        startTime: '00:00:01',
        startMs: 1000,
        endMs: 3000,
        english: 'Hello there.',
        chinese: '你好。',
      ),
      PlayerSubtitleLine(
        startTime: '00:00:04',
        startMs: 4000,
        endMs: 6000,
        english: 'How are you?',
        chinese: '你好吗？',
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(brightness: Brightness.dark),
        home: Scaffold(
          body: PlayerSubtitleList(
            lines: lines,
            activeIndex: 0,
            subtitleMode: '双语',
            currentWordIndex: 0,
            fontScale: 1,
            highlightWords: false,
            onTapLine: (_) {},
            onCollectWord: (_) {},
            onBookmarkLine: (_) {},
            onLoopFromLine: (_) {},
            onDictationLine: (int i) => dictation = i,
            onPracticeLine: (int i) => practice = i,
            onAiExplain: (_) {},
            studyDarkStyle: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('听写'), findsWidgets);
    expect(find.text('练习'), findsWidgets);

    // Active line uses compact chips (not full-width filled CTAs).
    final Size dictationSize = tester.getSize(
      find.byKey(const ValueKey<String>('subtitle-line-dictation-0')),
    );
    expect(dictationSize.height, lessThan(36));
    expect(dictationSize.width, lessThan(160));

    final Icon dictationIcon = tester.widget<Icon>(
      find.descendant(
        of: find.byKey(const ValueKey<String>('subtitle-line-dictation-0')),
        matching: find.byType(Icon),
      ),
    );
    expect(dictationIcon.color, AppDesignTokens.dangerText);

    await tester.tap(
      find.byKey(const ValueKey<String>('subtitle-line-dictation-0')),
    );
    await tester.pump();
    expect(dictation, 0);

    await tester.tap(
      find.byKey(const ValueKey<String>('subtitle-line-practice-0')),
    );
    await tester.pump();
    expect(practice, 0);
  });
}
