import 'package:common_learn_english/features/vocab/presentation/vocab_today_tab.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('Vocab shortcuts and return navigation $brightness', (
      tester,
    ) async {
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const Scaffold(
              body: SizedBox(width: 288, child: VocabSceneEntries()),
            ),
          ),
          for (final path in ['/serial-manga', '/ai-tutor/photo'])
            GoRoute(
              path: path,
              builder: (_, _) => Scaffold(body: Text(path)),
            ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        MaterialApp.router(
          theme: ThemeData(brightness: brightness),
          routerConfig: router,
        ),
      );
      for (final pair in [
        ('AI 漫剧', '/serial-manga'),
        ('见物能聊', '/ai-tutor/photo'),
      ]) {
        await tester.tap(find.text(pair.$1));
        await tester.pumpAndSettle();
        expect(find.text(pair.$2), findsOneWidget);
        router.pop();
        await tester.pumpAndSettle();
        expect(find.text(pair.$1), findsOneWidget);
      }
    });
  }
}
