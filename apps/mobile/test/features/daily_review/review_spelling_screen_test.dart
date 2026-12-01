import 'package:common_learn_english/features/daily_review/presentation/review_spelling_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('letter input completes and shows continue', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    SpellStageResult? result;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Builder(
            builder: (BuildContext context) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () async {
                    result = await Navigator.of(context).push<SpellStageResult>(
                      MaterialPageRoute<SpellStageResult>(
                        builder: (_) => ReviewSpellingScreen(
                          word: 'hello',
                          meaning: '你好',
                          showPhonics: true,
                          onSpeakSegment: (_) async {},
                        ),
                      ),
                    );
                  },
                  child: const Text('open-spell'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open-spell'));
    await tester.pumpAndSettle();

    final Finder field = find.byKey(const Key('review-spell-input'));
    expect(field, findsOneWidget);
    final TextEditingController controller =
        tester.widget<TextField>(field).controller!;

    controller.value = const TextEditingValue(
      text: 'helo',
      selection: TextSelection.collapsed(offset: 4),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.textContaining('不对'), findsOneWidget);

    controller.value = const TextEditingValue(
      text: 'hello',
      selection: TextSelection.collapsed(offset: 5),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(controller.text, 'hello');
    expect(
      find.text('检查通过').evaluate().isNotEmpty ||
          find.text('继续').evaluate().isNotEmpty ||
          find.text('检查拼写').evaluate().isNotEmpty,
      isTrue,
      reason:
          'after hello: 通过=${find.text('检查通过').evaluate().length} '
          '继续=${find.text('继续').evaluate().length} '
          '检查拼写=${find.text('检查拼写').evaluate().length} '
          '不对=${find.textContaining('不对').evaluate().length} '
          '拼 ·=${find.textContaining('拼').evaluate().length}',
    );
    expect(find.text('检查通过'), findsOneWidget);
    expect(find.byKey(const Key('review-spell-continue')), findsOneWidget);
    await tester.tap(find.byKey(const Key('review-spell-continue')));
    await tester.pumpAndSettle();
    expect(result, isNotNull);
    expect(result!.hadMistake, isTrue);
  });
}
