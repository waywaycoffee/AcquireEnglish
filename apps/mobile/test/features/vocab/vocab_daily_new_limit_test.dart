import 'package:common_learn_english/features/daily_review/domain/daily_review.dart';
import 'package:common_learn_english/features/daily_review/presentation/daily_review_provider.dart';
import 'package:common_learn_english/features/vocab/data/vocab_goal_store.dart';
import 'package:common_learn_english/features/vocab/domain/vocab_goal.dart';
import 'package:common_learn_english/features/vocab/presentation/vocab_today_tab.dart';
import 'package:common_learn_english/features/words/domain/syllabus_book.dart';
import 'package:common_learn_english/features/words/domain/word_review_settings.dart';
import 'package:common_learn_english/features/words/presentation/syllabus_books_provider.dart';
import 'package:common_learn_english/features/words/presentation/word_review_settings_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/src/framework.dart' show Override;

class _Settings extends WordReviewSettingsNotifier {
  _Settings(this._initial);

  final WordReviewSettings _initial;

  @override
  WordReviewSettings build() => _initial;
}

class _Review extends DailyReviewNotifier {
  _Review(this._initial);

  final DailyReviewState _initial;

  @override
  DailyReviewState build() => _initial;
}

class _Books extends SyllabusBooksNotifier {
  @override
  SyllabusBooksState build() => const SyllabusBooksState(
        imported: <SyllabusBook>[],
        activeBookId: '',
        ready: true,
      );
}

class _Goal extends VocabGoalNotifier {
  @override
  VocabGoal build() => VocabGoal.gaokao;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('applyVocabDailyNewLimit clamps and syncs settings + review', () async {
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        wordReviewSettingsProvider.overrideWith(
          () => _Settings(const WordReviewSettings(dailyNewLimit: 20)),
        ),
        dailyReviewProvider.overrideWith(
          () => _Review(const DailyReviewState(dailyNewLimit: 20)),
        ),
      ],
    );
    addTearDown(container.dispose);

    await applyVocabDailyNewLimit(container, 50);
    expect(container.read(wordReviewSettingsProvider).dailyNewLimit, 50);
    expect(container.read(dailyReviewProvider).dailyNewLimit, 50);

    await applyVocabDailyNewLimit(container, 999);
    expect(container.read(wordReviewSettingsProvider).dailyNewLimit, 150);
    expect(container.read(dailyReviewProvider).dailyNewLimit, 150);

    await applyVocabDailyNewLimit(container, -3);
    expect(container.read(wordReviewSettingsProvider).dailyNewLimit, 0);
    expect(container.read(dailyReviewProvider).dailyNewLimit, 0);
  });

  test('daily new presets stay within WordReviewSettings bounds', () {
    expect(kVocabDailyNewPresets.first, 0);
    expect(kVocabDailyNewPresets.last, 150);
    for (final int n in kVocabDailyNewPresets) {
      expect(
        const WordReviewSettings().copyWith(dailyNewLimit: n).dailyNewLimit,
        n,
      );
    }
  });

  testWidgets('背单词 today card exposes daily new limit and presets', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        wordReviewSettingsProvider.overrideWith(
          () => _Settings(const WordReviewSettings(dailyNewLimit: 20)),
        ),
        dailyReviewProvider.overrideWith(
          () => _Review(const DailyReviewState(dailyNewLimit: 20)),
        ),
        syllabusBooksProvider.overrideWith(_Books.new),
        vocabGoalProvider.overrideWith(_Goal.new),
        reviewSourcesProvider.overrideWithValue(const <ReviewSource>[]),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: VocabTodayTab(
              selectedMethod: VocabStudyMethod.sequential,
              onSelectMethod: (_) {},
              onOpenGraph: () {},
              onOpenList: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byKey(const Key('vocab-daily-new-limit')), findsOneWidget);
    expect(find.text('每天 20 词'), findsOneWidget);

    await tester.tap(find.byKey(const Key('vocab-daily-new-limit')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('每日新学数量'), findsOneWidget);
    expect(find.byKey(const Key('vocab-daily-new-preset-30')), findsOneWidget);

    await tester.tap(find.byKey(const Key('vocab-daily-new-preset-30')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(container.read(wordReviewSettingsProvider).dailyNewLimit, 30);
    expect(container.read(dailyReviewProvider).dailyNewLimit, 30);
    expect(find.text('每天 30 词'), findsOneWidget);
    expect(find.text('每日新学数量'), findsNothing);
  });
}
