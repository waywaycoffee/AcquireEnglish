import 'package:common_learn_english/features/vocab/presentation/vocab_star_word_card.dart';
import 'package:common_learn_english/features/words/domain/syllabus_book.dart';
import 'package:common_learn_english/features/words/presentation/word_book_provider.dart';
import 'package:common_learn_english/features/words/presentation/word_detail_screen.dart';
import 'package:common_learn_english/features/words/presentation/widgets/atlas/atlas_media_index.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/src/framework.dart' show Override;

class _Words extends WordBookNotifier {
  @override
  List<WordEntry> build() => const <WordEntry>[
        WordEntry(
          word: 'sunny',
          favorite: false,
          definitionCn: '晴朗的；阳光充足的',
          cefr: 'A1',
          occurrences: <WordOccurrence>[],
        ),
      ];
}

class _EmptyWords extends WordBookNotifier {
  @override
  List<WordEntry> build() => const <WordEntry>[];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('star map opens revealed WordDetailDialog, not review session', (
    WidgetTester tester,
  ) async {
    final SyllabusBook book = SyllabusBook(
      id: 'demo',
      title: '情景插画词书',
      examTag: 'A1',
      words: const <SyllabusWord>[
        SyllabusWord(
          word: 'sunny',
          gloss: '晴朗的；阳光充足的',
          cefr: 'A1',
          imageUrl: 'https://example.com/sunny.webp',
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          wordBookProvider.overrideWith(_Words.new),
          atlasImageIndexProvider.overrideWithValue(const <String, String>{}),
        ],
        child: MaterialApp(
          home: Consumer(
            builder: (BuildContext context, WidgetRef ref, _) {
              return Scaffold(
                body: TextButton(
                  onPressed: () {
                    openVocabStarWordCard(
                      context: context,
                      ref: ref,
                      rawWord: 'sunny',
                      book: book,
                    );
                  },
                  child: const Text('open-star'),
                ),
              );
            },
          ),
        ),
      ),
    );

    await tester.tap(find.text('open-star'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byType(WordDetailDialog), findsOneWidget);
    expect(find.text('单词详情'), findsOneWidget);
    expect(find.text('揭晓释义'), findsNothing);
    expect(find.textContaining('自由练习'), findsNothing);
  });

  testWidgets('star map upserts missing lemma then opens WordDetailDialog', (
    WidgetTester tester,
  ) async {
    final SyllabusBook book = SyllabusBook(
      id: 'demo',
      title: '情景插画词书',
      examTag: 'A1',
      words: const <SyllabusWord>[
        SyllabusWord(
          word: 'Aurora',
          gloss: '极光',
          cefr: 'B2',
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          wordBookProvider.overrideWith(_EmptyWords.new),
          atlasImageIndexProvider.overrideWithValue(const <String, String>{}),
        ],
        child: MaterialApp(
          home: Consumer(
            builder: (BuildContext context, WidgetRef ref, _) {
              return Scaffold(
                body: TextButton(
                  onPressed: () {
                    openVocabStarWordCard(
                      context: context,
                      ref: ref,
                      rawWord: 'Aurora',
                      book: book,
                    );
                  },
                  child: const Text('open-star'),
                ),
              );
            },
          ),
        ),
      ),
    );

    await tester.tap(find.text('open-star'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));

    expect(tester.takeException(), isNull);
    expect(find.byType(WordDetailDialog), findsOneWidget);
    expect(find.text('单词详情'), findsOneWidget);
  });
}
