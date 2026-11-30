import 'package:common_learn_english/features/share/presentation/moments_share_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('listening poster shows dual learn stats', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      const MaterialApp(
        home: MomentsShareScreen(
          kind: MomentsShareKind.listening,
          heroTitle: 'Friends · S01E03 口语精听',
          words: 36,
          phrases: 12,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('今日打卡'), findsOneWidget);
    expect(find.text('今日学会'), findsOneWidget);
    expect(find.text('36'), findsOneWidget);
    expect(find.text('12'), findsOneWidget);
    expect(find.text('学会 单词'), findsOneWidget);
    expect(find.text('学会 词组'), findsOneWidget);
    expect(find.text('扫码一起学'), findsOneWidget);
    expect(find.textContaining('今日学习报告'), findsOneWidget);
  });

  testWidgets('reading poster uses reading badge and section', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: MomentsShareScreen(
          kind: MomentsShareKind.reading,
          heroTitle: 'The Little Prince · Ch.4',
          words: 28,
          phrases: 9,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('阅读打卡'), findsOneWidget);
    expect(find.text('今日阅读'), findsOneWidget);
    expect(find.text('28'), findsOneWidget);
    expect(find.text('9'), findsOneWidget);
  });

  testWidgets('dubbing poster shows score and grade pills', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: MomentsShareScreen(
          kind: MomentsShareKind.dubbing,
          heroTitle: 'Friends · S01E03 配音片段',
          score: 92,
          rhythmGrade: 'A',
          clarityGrade: 'A-',
          durationLabel: '2:36',
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('配音打卡'), findsOneWidget);
    expect(find.text('92'), findsOneWidget);
    expect(find.text('配音得分'), findsOneWidget);
    expect(find.text('今日配音'), findsOneWidget);
    expect(find.text('节奏 A'), findsOneWidget);
    expect(find.text('清晰 A-'), findsOneWidget);
    expect(find.text('时长 2:36'), findsOneWidget);
    expect(find.text('扫码一起配'), findsOneWidget);
  });
}
