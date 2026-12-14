import 'package:common_learn_english/features/ai_tutor/domain/liveclass_sample_lesson.dart';
import 'package:common_learn_english/features/ai_tutor/presentation/ai_tutor_liveclass_screen.dart';
import 'package:common_learn_english/features/digital_human/presentation/oral_hub_screen.dart';
import 'package:common_learn_english/features/exam/data/exam_error_book_store.dart';
import 'package:common_learn_english/features/exam/presentation/exam_errorbook_screen.dart';
import 'package:common_learn_english/features/navigation/presentation/navigation_destination.dart';
import 'package:common_learn_english/features/navigation/presentation/shell_tab_bar.dart';
import 'package:common_learn_english/features/shell/presentation/door_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'phone tabs navigate and keep the study and play entries accessible',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final GoRouter router = GoRouter(
        initialLocation: '/library',
        routes: <RouteBase>[
          for (final AppNavDestination destination
              in AppNavDestination.shellDestinations)
            GoRoute(
              path: destination.route,
              builder: (_, GoRouterState state) {
                if (state.uri.queryParameters['hub'] == 'study') {
                  return const StudyDoorScreen();
                }
                if (destination == AppNavDestination.oralCoach) {
                  return const OralHubScreen();
                }
                if (destination == AppNavDestination.battle) {
                  return const PlayDoorScreen();
                }
                if (destination == AppNavDestination.settings) {
                  return const MineDoorScreen();
                }
                return Scaffold(
                  bottomNavigationBar: ShellTabBar(current: destination),
                );
              },
            ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(child: MaterialApp.router(routerConfig: router)),
      );
      await tester.pumpAndSettle();
      const Map<String, String> paths = <String, String>{
        '读读': '/reading',
        '说说': '/oral',
        '学学': '/vocab?hub=study',
        '玩玩': '/battle',
        '我的': '/settings',
        '看看': '/library',
      };
      for (final MapEntry<String, String> entry in paths.entries) {
        await tester.tap(
          find.descendant(
            of: find.byType(ShellTabBar),
            matching: find.text(entry.key),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          router.routeInformationProvider.value.uri.toString(),
          entry.value,
        );
        if (entry.key == '说说') {
          expect(find.text('说说'), findsNWidgets(2));
          expect(find.text('双人对练').hitTestable(), findsOneWidget);
          expect(find.text('拍照识词').hitTestable(), findsOneWidget);
        }
        if (entry.key == '学学') {
          await tester.scrollUntilVisible(
            find.text('自然拼读'),
            240,
            scrollable: find.byType(Scrollable).first,
          );
          expect(find.text('听力小测').hitTestable(), findsOneWidget);
          expect(find.text('错题本').hitTestable(), findsOneWidget);
          expect(find.text('自然拼读').hitTestable(), findsOneWidget);
          expect(find.text('语法闯关'), findsOneWidget);
          expect(find.text('考试备考'), findsOneWidget);
          await tester.scrollUntilVisible(
            find.text('单词'),
            -240,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.tap(find.text('单词'));
          await tester.pumpAndSettle();
          expect(find.byType(StudyDoorScreen), findsNothing);
          router.pop();
          await tester.pumpAndSettle();
          expect(find.byType(StudyDoorScreen), findsOneWidget);
        }
        if (entry.key == '玩玩') {
          await tester.scrollUntilVisible(
            find.text('赛季排行'),
            240,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          expect(find.text('赛季排行').hitTestable(), findsOneWidget);
        }
        if (entry.key == '我的') expect(find.text('学习成长'), findsOneWidget);
      }
      expect(AppNavDestination.home.shellLabel, '学学');
      expect(AppNavDestination.textbooks.shellLabel, '读读');
      expect(AppNavDestination.growth.shellLabel, '我的');
    },
  );

  testWidgets('filtered mistake review hides answers until revealed', (
    WidgetTester tester,
  ) async {
    final List<ExamErrorItem> items = <ExamErrorItem>[
      for (final String id in <String>['1', '2'])
        ExamErrorItem(
          id: id,
          familyId: '',
          skill: 'grammar',
          prompt: '题目$id',
          wrongAnswer: 'B',
          correctAnswer: 'A',
          createdAtMs: 0,
        ),
    ];
    await tester.pumpWidget(MaterialApp(home: ExamMistakeReview(items: items)));
    expect(find.text('题目1'), findsOneWidget);
    expect(find.text('参考答案：A'), findsNothing);
    await tester.tap(find.text('查看答案'));
    await tester.pumpAndSettle();
    expect(find.text('参考答案：A'), findsOneWidget);
    await tester.tap(find.text('下一题'));
    await tester.pumpAndSettle();
    expect(find.text('题目2'), findsOneWidget);
    expect(find.text('参考答案：A'), findsNothing);
  });

  testWidgets('quiz uses server answer and refuses invalid answer indices', (
    WidgetTester tester,
  ) async {
    LiveclassScene quiz(int correct) =>
        LiveclassLesson.tryFromGeneratedPayload(<String, dynamic>{
          'scene_list': <Map<String, dynamic>>[
            <String, dynamic>{
              'type': 'quiz_choice',
              'question': <String, dynamic>{
                'prompt': 'Pick a fruit',
                'choices': <String>['coffee', 'apple'],
                'correct_index': correct,
              },
            },
          ],
        })!.scenes.first;
    expect(quiz(5).quizOptions, isEmpty);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: LiveclassQuizCard(scene: quiz(1))),
      ),
    );
    await tester.tap(find.text('A. coffee'));
    await tester.pumpAndSettle();
    expect(find.textContaining('再试一次'), findsOneWidget);
    await tester.tap(find.text('B. apple'));
    await tester.pumpAndSettle();
    expect(find.textContaining('回答正确'), findsOneWidget);
  });
}
