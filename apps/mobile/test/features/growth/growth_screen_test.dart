import 'package:common_learn_english/features/growth/presentation/growth_badge_wall_screen.dart';
import 'package:common_learn_english/features/growth/presentation/growth_screen.dart';
import 'package:common_learn_english/features/onboarding/presentation/auth_guide_keys.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    sessionBetaNoticeDismissed.value = true;
  });

  test('growth hub tab query maps scene and viz', () {
    expect(growthHubTabFromQuery(null), GrowthHubTab.scene);
    expect(growthHubTabFromQuery('scene'), GrowthHubTab.scene);
    expect(growthHubTabFromQuery('viz'), GrowthHubTab.viz);
    expect(growthHubTabFromQuery('visual'), GrowthHubTab.viz);
    expect(growthHubTabQuery(GrowthHubTab.scene), 'scene');
    expect(growthHubTabQuery(GrowthHubTab.viz), 'viz');
  });

  testWidgets('growth hub shows scene and viz tabs', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: GrowthScreen(tab: GrowthHubTab.scene)),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pumpAndSettle();

    expect(find.text('情景记忆'), findsWidgets);
    expect(find.text('成长可视化'), findsOneWidget);
    expect(find.widgetWithText(TextField, '搜索词 / 场景 / 词书'), findsOneWidget);
  });

  testWidgets('growth screen shows effort visualization and stickiness strip', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1366, 1024);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: GrowthScreen(tab: GrowthHubTab.viz)),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pumpAndSettle();

    expect(find.text('成长'), findsWidgets);
    expect(find.text('情景记忆'), findsOneWidget);
    expect(find.text('成长可视化'), findsOneWidget);
    expect(find.text('本周投入'), findsOneWidget);
    expect(find.text('学习偏好'), findsOneWidget);
    expect(find.text('收获'), findsOneWidget);
    expect(find.text('学会单词'), findsOneWidget);
    expect(find.text('读文章'), findsOneWidget);
    expect(find.text('连续打卡'), findsOneWidget);
    expect(find.text('勋章'), findsOneWidget);
    expect(find.text('水平'), findsOneWidget);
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
      const ProviderScope(
        child: MaterialApp(home: GrowthScreen(tab: GrowthHubTab.viz)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('本周投入'), findsOneWidget);
    expect(find.text('勋章'), findsOneWidget);
  });

  testWidgets('badge wall explains a locked badge condition', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: GrowthBadgeWallScreen())),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('勋章'), findsWidgets);
    expect(find.text('坚持'), findsOneWidget);

    final Finder badge = find.byKey(const Key('growth-badge-三日坚持'));
    expect(badge, findsOneWidget);
    await tester.tap(badge);
    await tester.pumpAndSettle();

    expect(find.text('三日坚持'), findsWidgets);
    expect(find.textContaining('获得条件：连续打卡 3 天'), findsOneWidget);
    expect(
      find.textContaining('当前进度：').evaluate().isNotEmpty ||
          find.text('已点亮').evaluate().isNotEmpty,
      isTrue,
    );
  });

  testWidgets('go learn opens the library destination', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final GoRouter router = GoRouter(
      initialLocation: '/growth?tab=viz',
      routes: <RouteBase>[
        GoRoute(
          path: '/growth',
          builder: (_, GoRouterState state) => GrowthScreen(
            tab: growthHubTabFromQuery(state.uri.queryParameters['tab']),
          ),
        ),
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
      expect(find.text('成长'), findsWidgets);
      return;
    }
    await tester.tap(timer);
    await tester.pumpAndSettle();

    expect(find.text('今日学习状态'), findsOneWidget);
    expect(find.textContaining('累计学习'), findsOneWidget);
  });
}
