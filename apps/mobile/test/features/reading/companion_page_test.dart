import 'dart:async';

import 'package:common_learn_english/features/reading/presentation/widgets/companion_page.dart';
import 'package:common_learn_english/features/reading/presentation/widgets/tap_page_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final List<int> changes = <int>[];
  final List<int> requests = <int>[];

  Future<void> open(
    WidgetTester tester, {
    bool picture = false,
    bool standalone = false,
    Future<String> Function(int)? load,
  }) async {
    changes.clear();
    requests.clear();
    tester.view.physicalSize = const Size(360, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: Text('Open'))),
    );
    final CompanionBook book = CompanionBook(
      index: 1,
      length: 3,
      pageAt: (int i) => CompanionPage(
        title: 'A book',
        number: i + 4,
        total: 9,
        imageUrl: picture ? 'https://book.invalid/$i.jpg' : '',
      ),
      textAt: (int i) async {
        requests.add(i);
        return load?.call(i) ?? 'Page $i';
      },
      onPageChanged: (int _) => fail('The sheet cannot commit reader changes'),
    );
    unawaited(
      showCompanionPage(
        tester.element(find.text('Open')),
        source: 'A book · 5',
        text: 'Initial text',
        book: standalone ? null : book,
        onIndexChanged: changes.add,
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String tooltip) async {
    await tester.tap(find.byTooltip(tooltip));
    await tester.pumpAndSettle();
  }

  testWidgets('standalone excerpts still open without book navigation', (
    WidgetTester tester,
  ) async {
    await open(tester, standalone: true);
    expect(find.text('A book · 5'), findsOneWidget);
    expect(find.text('Initial text'), findsOneWidget);
    expect(find.byTooltip('下一页'), findsNothing);
    await tap(tester, '关闭原文');
    expect(changes, isEmpty);
  });

  testWidgets(
    'arrows stop at book bounds and stale text cannot overwrite a swipe',
    (WidgetTester tester) async {
      final Completer<String> pending = Completer<String>();
      await open(
        tester,
        load: (int i) async => i == 2 ? pending.future : 'Page $i',
      );
      expect(requests, isEmpty);
      expect(find.text('5 / 9 页'), findsOneWidget);
      await tester.tap(find.byTooltip('下一页'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('6 / 9 页'), findsOneWidget);
      expect(
        tester
            .widget<IconButton>(
              find.widgetWithIcon(IconButton, Icons.chevron_right_rounded),
            )
            .onPressed,
        isNull,
      );
      await tester.drag(find.byType(PageView), const Offset(296, 0));
      await tester.pumpAndSettle();
      expect(find.text('Initial text'), findsOneWidget);
      await tap(tester, '上一页');
      pending.complete('Delayed text');
      await tester.pumpAndSettle();
      expect(find.text('Delayed text'), findsNothing);
      expect(find.text('Page 0'), findsOneWidget);
      expect(find.text('4 / 9 页'), findsOneWidget);
      expect(
        tester
            .widget<IconButton>(
              find.widgetWithIcon(IconButton, Icons.chevron_left_rounded),
            )
            .onPressed,
        isNull,
      );
      expect(changes, <int>[2, 1, 0]);
      expect(requests, <int>[2, 0]);
      await tap(tester, '关闭原文');
    },
  );

  testWidgets(
    'failed text loads can be retried without leaving the same page',
    (WidgetTester tester) async {
      await open(
        tester,
        load: (int i) async {
          if (requests.length == 1) throw StateError('No connection');
          return 'Recovered page $i';
        },
      );
      await tap(tester, '下一页');
      await tester.tap(find.text('重新加载原文'));
      await tester.pumpAndSettle();
      expect(changes, <int>[2]);
      expect(requests, <int>[2, 2]);
      expect(find.text('Recovered page 2'), findsOneWidget);
      await tap(tester, '关闭原文');
    },
  );

  testWidgets(
    'swipe directly on a picture, zoom and pan, then turn by button',
    (WidgetTester tester) async {
      await open(tester, picture: true);
      final Finder image = find.byType(TapPageImage);
      expect(tester.widget<TapPageImage>(image).url, endsWith('1.jpg'));
      await tester.timedDrag(
        image,
        const Offset(-235, 0),
        const Duration(milliseconds: 250),
      );
      await tester.pumpAndSettle();
      expect(changes, <int>[2]);
      expect(tester.widget<TapPageImage>(image).url, endsWith('2.jpg'));
      expect(find.text('Page 2'), findsOneWidget);
      final Offset center = tester.getCenter(image);
      final TestGesture a = await tester.startGesture(
        center - const Offset(25, 0),
        pointer: 1,
      );
      final TestGesture b = await tester.startGesture(
        center + const Offset(25, 0),
        pointer: 2,
      );
      for (int i = 1; i <= 8; i++) {
        await a.moveBy(const Offset(-9, 0));
        await b.moveBy(const Offset(9, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await a.up();
      await b.up();
      await tester.pumpAndSettle();
      final TransformationController tx = tester
          .widget<InteractiveViewer>(find.byType(InteractiveViewer))
          .transformationController!;
      expect(tx.value.getMaxScaleOnAxis(), greaterThan(1.05));
      final double x = tx.value.getTranslation().x;
      await tester.timedDrag(
        find.byType(InteractiveViewer),
        const Offset(155, 0),
        const Duration(milliseconds: 250),
      );
      await tester.pumpAndSettle();
      expect(tx.value.getTranslation().x, greaterThan(x));
      expect(changes, <int>[2]);
      await tap(tester, '上一页');
      expect(changes, <int>[2, 1]);
      expect(find.text('Initial text'), findsOneWidget);
      expect(tester.widget<TapPageImage>(image).url, endsWith('1.jpg'));
      await tap(tester, '关闭原文');
    },
  );
}
