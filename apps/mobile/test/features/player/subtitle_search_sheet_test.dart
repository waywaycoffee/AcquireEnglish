import 'package:common_learn_english/features/player/presentation/player_mock_state.dart';
import 'package:common_learn_english/features/player/presentation/widgets/subtitle_search_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('searches both languages and returns only the selected cue', (
    WidgetTester tester,
  ) async {
    int? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (BuildContext context) => TextButton(
              onPressed: () async {
                selected = await showSubtitleSearchSheet(
                  context,
                  const <PlayerSubtitleLine>[
                    PlayerSubtitleLine(
                      startTime: '00:03',
                      startMs: 3000,
                      endMs: 5000,
                      english: 'Time to go',
                      chinese: '该走了',
                    ),
                    PlayerSubtitleLine(
                      startTime: '00:08',
                      startMs: 8000,
                      endMs: 9000,
                      english: 'What time is it?',
                      chinese: '几点了？',
                    ),
                  ],
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'TIME');
    await tester.pumpAndSettle();
    expect(find.text('找到 2 句'), findsOneWidget);
    expect(selected, isNull);
    await tester.enterText(find.byType(TextField), '几点');
    await tester.pumpAndSettle();
    expect(find.text('找到 1 句'), findsOneWidget);
    expect(find.text('00:08'), findsOneWidget);
    await tester.tap(find.text('What time is it?'));
    await tester.pumpAndSettle();
    expect(selected, 1);
  });
}
