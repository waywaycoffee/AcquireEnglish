import 'package:common_learn_english/features/home/presentation/home_inpage_tabs.dart';
import 'package:common_learn_english/features/navigation/presentation/navigation_destination.dart';
import 'package:common_learn_english/features/navigation/presentation/shell_tab_bar.dart';
import 'package:common_learn_english/router/app_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  test('startup retains required gates and lands on the unified home', () {
    for (final bool splash in <bool>[false, true]) {
      for (final bool login in <bool>[false, true]) {
        for (final bool profile in <bool>[false, true]) {
          expect(
            appEntryLocation(
              splashDone: splash,
              signedIn: login,
              onboardingDone: profile,
            ),
            !splash
                ? '/onboarding/auth-guide'
                : !login
                ? SGRoute.login.route
                : !profile
                ? '/onboarding'
                : '/home',
          );
        }
      }
    }
    expect(AppNavDestination.library.shellRoute, SGRoute.home.route);
    expect(AppNavDestination.library.route, '/library');
  });

  testWidgets('看看 opens the video hub while 今日待办 stays available', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final GoRouter router = GoRouter(
      initialLocation: '/vocab',
      routes: <RouteBase>[
        GoRoute(
          path: '/vocab',
          builder: (_, _) => const Scaffold(
            bottomNavigationBar: ShellTabBar(current: AppNavDestination.words),
          ),
        ),
        GoRoute(
          path: '/home',
          builder: (_, state) => Scaffold(
            body: HomeInpageTabBar(
              value: switch (state.uri.queryParameters['tab']) {
                'study' => HomeInpageTab.study,
                'recommend' => HomeInpageTab.recommend,
                'config' => HomeInpageTab.settings,
                _ => null,
              },
            ),
            bottomNavigationBar: const ShellTabBar(
              current: AppNavDestination.home,
            ),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.tap(find.text('看看'));
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.toString(), '/home');
    for (final (String label, String path) in <(String, String)>[
      ('今日待办', '/home?tab=study'),
      ('推荐', '/home?tab=recommend'),
      ('配置', '/home?tab=config'),
      ('视频', '/home'),
      ('今日待办', '/home?tab=study'),
      ('看看', '/home'),
    ]) {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.toString(), path);
    }
  });
}
