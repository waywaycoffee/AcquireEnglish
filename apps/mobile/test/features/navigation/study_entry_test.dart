import 'package:common_learn_english/features/home/presentation/home_inpage_tabs.dart';
import 'package:common_learn_english/features/navigation/presentation/navigation_destination.dart';
import 'package:common_learn_english/features/navigation/presentation/shell_tab_bar.dart';
import 'package:common_learn_english/router/app_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  test('startup retains required gates and lands on the study dashboard', () {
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
    expect(AppNavDestination.library.shellRoute, SGRoute.library.route);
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
        for (final AppNavDestination d in <AppNavDestination>[
          AppNavDestination.words,
          AppNavDestination.home,
          AppNavDestination.library,
        ])
          GoRoute(
            path: d.route,
            builder: (BuildContext context, GoRouterState state) => Scaffold(
              body: d == AppNavDestination.home
                  ? HomeInpageTabBar(
                      value: HomeInpageTab.study,
                      onChanged: (_) {},
                    )
                  : d == AppNavDestination.library
                  ? TextButton(
                      onPressed: () => context.push('/home'),
                      child: const Text('今日待办'),
                    )
                  : Text(d.route),
              bottomNavigationBar: ShellTabBar(current: d),
            ),
          ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.tap(find.text('看看'));
    await tester.pumpAndSettle();
    expect(find.text('今日待办'), findsOneWidget);
    await tester.tap(find.text('今日待办'));
    await tester.pumpAndSettle();
    expect(find.text('视频'), findsOneWidget);
    await tester.tap(find.text('看看'));
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/library');
  });
}
