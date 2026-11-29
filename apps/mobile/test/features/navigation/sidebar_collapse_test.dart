import 'package:common_learn_english/features/navigation/presentation/collapsible_sidebar_layout.dart';
import 'package:common_learn_english/features/navigation/presentation/sidebar_collapsed_provider.dart';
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
  testWidgets('handle hides and shows sidebar, and persists', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    expect(find.text('sidebar'), findsOneWidget);

    await tester.tap(find.byKey(CollapsibleSidebarLayout.handleKey));
    await tester.pumpAndSettle();
    expect(find.text('sidebar'), findsNothing);
    expect(find.byIcon(Icons.chevron_right_rounded), findsOneWidget);
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(kSidebarCollapsedPrefsKey), isTrue);

    await tester.tap(find.byKey(CollapsibleSidebarLayout.handleKey));
    await tester.pumpAndSettle();
    expect(find.text('sidebar'), findsOneWidget);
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
}
