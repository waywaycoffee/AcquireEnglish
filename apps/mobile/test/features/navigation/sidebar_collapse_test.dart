import 'package:common_learn_english/features/navigation/presentation/collapsible_sidebar_layout.dart';
import 'package:common_learn_english/features/navigation/presentation/navigation_destination.dart';
import 'package:common_learn_english/features/navigation/presentation/sidebar_collapsed_provider.dart';
import 'package:common_learn_english/features/shared/presentation/pad/pad_scaffold.dart';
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
    // Open rail: no floating orphan handle (Pencil shell).
    expect(find.byKey(CollapsibleSidebarLayout.handleKey), findsNothing);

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
    expect(find.byKey(CollapsibleSidebarLayout.handleKey), findsNothing);
    expect(prefs.getBool(kSidebarCollapsedPrefsKey), isFalse);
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
}
