import 'package:common_learn_english/features/navigation/presentation/navigation_destination.dart';
import 'package:common_learn_english/features/navigation/presentation/shell_tab_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  for (final Brightness brightness in Brightness.values) {
    testWidgets('all six arcade destinations open in $brightness', (
      WidgetTester tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final List<AppNavDestination> destinations =
          AppNavDestination.shellDestinations;
      final GoRouter router = GoRouter(
        initialLocation: destinations.first.shellRoute,
        routes: <RouteBase>[
          for (final AppNavDestination destination in destinations)
            GoRoute(
              path: destination.shellRoute,
              builder: (_, _) => Scaffold(
                body: Text(destination.shellRoute),
                bottomNavigationBar: ShellTabBar(
                  current: destination,
                  arcade: true,
                ),
              ),
            ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        MaterialApp.router(
          routerConfig: router,
          theme: ThemeData(brightness: brightness),
          builder: (BuildContext context, Widget? child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(1.4)),
            child: child!,
          ),
        ),
      );
      for (final AppNavDestination destination in destinations) {
        final Finder tab = find.text(destination.shellLabel);
        expect(tab, findsOneWidget);
        await tester.tap(tab);
        await tester.pumpAndSettle();
        expect(find.text(destination.shellRoute), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });
  }
}
