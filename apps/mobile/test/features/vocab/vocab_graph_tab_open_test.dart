import 'package:common_learn_english/features/daily_review/domain/daily_review.dart';
import 'package:common_learn_english/features/daily_review/presentation/daily_review_provider.dart';
import 'package:common_learn_english/features/vocab/presentation/vocab_galaxy_view.dart';
import 'package:common_learn_english/features/vocab/presentation/vocab_graph_tab.dart';
import 'package:common_learn_english/features/words/domain/syllabus_book.dart';
import 'package:common_learn_english/features/words/presentation/syllabus_books_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/src/framework.dart' show Override;

class _Books extends SyllabusBooksNotifier {
  _Books(this._book);

  final SyllabusBook _book;

  @override
  SyllabusBooksState build() => SyllabusBooksState(
        imported: <SyllabusBook>[_book],
        activeBookId: _book.id,
        ready: true,
      );
}

class _Review extends DailyReviewNotifier {
  @override
  DailyReviewState build() => const DailyReviewState();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('opening VocabGraphTab with large book does not throw', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final SyllabusBook book = SyllabusBook(
      id: 'gaokao_core',
      title: '高考核心',
      examTag: '高考',
      words: <SyllabusWord>[
        for (int i = 0; i < 4200; i++)
          SyllabusWord(
            word: 'lemma$i',
            gloss: '释义$i',
            cefr: 'B1',
            topic: i % 5 == 0 ? 'education' : 'daily',
          ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          syllabusBooksProvider.overrideWith(() => _Books(book)),
          dailyReviewProvider.overrideWith(_Review.new),
        ],
        child: const MaterialApp(
          home: Scaffold(body: VocabGraphTab()),
        ),
      ),
    );

    // First frame shows loading while layout is deferred.
    expect(find.textContaining('正在绘制星图'), findsOneWidget);

    await tester.pump(); // post-frame layout
    await tester.pump(const Duration(milliseconds: 50));

    expect(tester.takeException(), isNull);
    expect(find.byType(VocabGalaxyView), findsOneWidget);
    expect(find.textContaining('话题臂'), findsOneWidget);
  });
}
