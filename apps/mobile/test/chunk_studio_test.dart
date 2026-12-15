import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:common_learn_english/features/phrases/presentation/chunk_studio.dart';
import 'package:common_learn_english/features/phrases/presentation/phrase_book_provider.dart';
import 'package:common_learn_english/features/settings/presentation/settings_provider.dart';

class _Settings extends LearningSettingsNotifier {
  @override
  LearningSettingsState build() => LearningSettingsState.defaults();
}

class _Book extends PhraseBookNotifier {
  @override
  List<PhraseEntry> build() => [];
}

void main() {
  testWidgets('open from a sentence, disambiguate, switch tasks and return', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          learningSettingsProvider.overrideWith(_Settings.new),
          phraseBookProvider.overrideWith(_Book.new),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: ChunkContextLink(
              sentence: 'I picked up Spanish.',
              focus: 'picked',
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.textContaining('学本句语块'));
    await tester.pumpAndSettle();
    expect(find.text('自然学会'), findsOneWidget);
    expect(find.text('捡起物品'), findsNothing);
    await tester.tap(find.text('自然学会'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('开始练习'), findsOneWidget);
    for (final item in ['选义', '挖空', '判断', '找不同', '对话']) {
      await tester.tap(find.text(item));
      await tester.pump(const Duration(milliseconds: 350));
      expect(tester.takeException(), isNull);
    }
    await tester.tap(find.text('回到目录'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('语块情景课'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
