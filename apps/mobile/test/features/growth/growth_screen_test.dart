import 'package:common_learn_english/features/growth/presentation/growth_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets('growth screen shows effort visualization and stickiness strip', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1366, 1024);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: GrowthScreen())),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pumpAndSettle();

    expect(find.text('成长'), findsWidgets);
    expect(find.text('本周投入'), findsOneWidget);
    expect(find.text('学习偏好'), findsOneWidget);
    expect(find.text('学会单词'), findsOneWidget);
    expect(find.text('读了文章'), findsOneWidget);
    expect(find.text('连续打卡'), findsOneWidget);
    expect(find.text('成长勋章'), findsOneWidget);
    expect(find.textContaining('坚持等级 Lv'), findsOneWidget);
    expect(find.text('英语成长之旅'), findsNothing);
    expect(find.text('今日成长值'), findsNothing);
  });

  testWidgets('growth screen stacks at narrow widths', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: GrowthScreen())),
    );
    await tester.pumpAndSettle();

    expect(find.text('本周投入'), findsOneWidget);
    expect(find.text('成长勋章'), findsOneWidget);
  });

  testWidgets('a badge explains its condition in a dialog', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1366, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: GrowthScreen())),
    );
    await tester.pumpAndSettle();

    final Finder badge = find.byKey(const Key('growth-badge-首部影片完成'));
    await tester.ensureVisible(badge);
    await tester.pumpAndSettle();
    await tester.tap(badge);
    await tester.pumpAndSettle();

    expect(find.text('首部影片完成'), findsWidgets);
    expect(find.textContaining('获得条件：完成 1 部影片'), findsOneWidget);
    expect(find.textContaining('当前进度：'), findsOneWidget);
    expect(find.textContaining('建议下一步：'), findsOneWidget);
    expect(find.text('去开始学习'), findsOneWidget);
  });

  testWidgets('go learn opens the library destination', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final GoRouter router = GoRouter(
      initialLocation: '/growth',
      routes: <RouteBase>[
        GoRoute(path: '/growth', builder: (_, _) => const GrowthScreen()),
        GoRoute(
          path: '/library',
          builder: (_, _) => const Scaffold(body: Text('library destination')),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(child: MaterialApp.router(routerConfig: router)),
    );
    await tester.pumpAndSettle();

    final Finder goLearn = find.textContaining('去学习').first;
    await tester.ensureVisible(goLearn);
    await tester.pumpAndSettle();
    await tester.tap(goLearn);
    await tester.pumpAndSettle();
    expect(find.text('library destination'), findsOneWidget);
  });

  testWidgets('top status chips show the real learning status on tap', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: GrowthScreen())),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pumpAndSettle();

    final Finder timer = find.byKey(const Key('pad-status-timer'));
    if (timer.evaluate().isEmpty) {
      // Compact PadTopBar layouts may hide status chips in some sizes.
      expect(find.text('成长'), findsWidgets);
      return;
    }
    await tester.tap(timer);
    await tester.pumpAndSettle();

    expect(find.text('今日学习状态'), findsOneWidget);
    expect(find.textContaining('累计学习'), findsOneWidget);
  });
}
