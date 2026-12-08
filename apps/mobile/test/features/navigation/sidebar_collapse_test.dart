import 'package:common_learn_english/features/navigation/presentation/collapsible_sidebar_layout.dart';
import 'package:common_learn_english/features/navigation/presentation/navigation_destination.dart';
import 'package:common_learn_english/features/navigation/presentation/sidebar_collapsed_provider.dart';
import 'package:common_learn_english/features/shared/presentation/pad/pad_scaffold.dart';
import 'package:common_learn_english/features/shared/presentation/pad/pad_top_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _app() => const ProviderScope(
  child: MediaQuery(
    data: MediaQueryData(disableAnimations: true),
    child: MaterialApp(
      home: Scaffold(
        body: CollapsibleSidebarLayout(
          sidebarExtent: 200,
          sidebar: SizedBox(width: 200, child: Text('sidebar')),
          content: Center(child: Text('content')),
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('long-press collapses; edge handle restores and persists', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    expect(find.text('sidebar'), findsOneWidget);

    await tester.longPress(find.text('sidebar'));
    await tester.pumpAndSettle();
    expect(find.text('sidebar'), findsNothing);
    expect(find.byKey(CollapsibleSidebarLayout.handleKey), findsOneWidget);
    expect(find.byIcon(Icons.chevron_right_rounded), findsOneWidget);
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(kSidebarCollapsedPrefsKey), isTrue);

    await tester.tap(find.byKey(CollapsibleSidebarLayout.handleKey));
    await tester.pumpAndSettle();
    expect(find.text('sidebar'), findsOneWidget);
    expect(prefs.getBool(kSidebarCollapsedPrefsKey), isFalse);

    // Collapse again via the same elevated edge handle (not only long-press).
    await tester.tap(find.byKey(CollapsibleSidebarLayout.handleKey));
    await tester.pumpAndSettle();
    expect(find.text('sidebar'), findsNothing);
    expect(prefs.getBool(kSidebarCollapsedPrefsKey), isTrue);

    // Missed taps near the chip must not matter; center of handle still works.
    await tester.tap(find.byKey(CollapsibleSidebarLayout.handleKey));
    await tester.pumpAndSettle();
    expect(find.text('sidebar'), findsOneWidget);
  });

  testWidgets('restores collapsed preference on launch', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      kSidebarCollapsedPrefsKey: true,
    });
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    expect(find.text('sidebar'), findsNothing);
    expect(find.text('content'), findsOneWidget);
  });

  testWidgets('PadScaffold auto-collapses on non-home modules', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final ProviderContainer container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MediaQuery(
          data: MediaQueryData(size: Size(390, 844), disableAnimations: true),
          child: MaterialApp(
            home: PadScaffold(
              currentDestination: AppNavDestination.library,
              showContinueLearning: false,
              body: Center(child: Text('module-body')),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(container.read(sidebarCollapsedProvider), isTrue);
    expect(find.text('module-body'), findsOneWidget);
  });

  testWidgets('PadBackButton reveal survives PadScaffold remount', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final ProviderContainer container = ProviderContainer();
    addTearDown(container.dispose);

    Future<void> pumpScaffold() async {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MediaQuery(
            data: const MediaQueryData(
              size: Size(390, 844),
              disableAnimations: true,
            ),
            child: MaterialApp(
              home: PadScaffold(
                key: UniqueKey(),
                currentDestination: AppNavDestination.library,
                showContinueLearning: false,
                body: Center(
                  child: PadBackButton(
                    tooltip: '打开导航',
                    revealSidebarOnlyWhenCollapsed: true,
                    onPressed: () {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await pumpScaffold();
    expect(container.read(sidebarCollapsedProvider), isTrue);

    await tester.tap(find.byType(PadBackButton));
    await tester.pumpAndSettle();
    expect(container.read(sidebarCollapsedProvider), isFalse);

    await pumpScaffold();
    expect(container.read(sidebarCollapsedProvider), isFalse);
  });
}
