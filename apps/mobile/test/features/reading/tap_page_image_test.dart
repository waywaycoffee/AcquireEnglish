import 'dart:async';
import 'dart:ui' as ui;

import 'package:common_learn_english/features/reading/presentation/widgets/tap_page_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const String first = '/book/first.jpg';
  const String second = '/book/second.jpg';
  final List<double> aspects = <double>[];
  Widget page(String url) => MaterialApp(
    home: Scaffold(
      body: TapPageImage(url: url, onAspect: aspects.add),
    ),
  );

  Completer<ImageInfo> prepare(String url) {
    final Completer<ImageInfo> image = Completer<ImageInfo>();
    PaintingBinding.instance.imageCache.putIfAbsent(
      NetworkImage(url),
      () => OneFrameImageStreamCompleter(image.future),
    );
    return image;
  }

  setUp(() {
    aspects.clear();
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
  });

  testWidgets('retry uses the recovered frame for both display and aspect', (
    WidgetTester tester,
  ) async {
    final ui.Image image = (await tester.runAsync(
      () => createTestImage(width: 80, height: 50),
    ))!;
    final Completer<ImageInfo> broken = prepare(first);
    await tester.pumpWidget(page(first));
    await tester.pump();
    broken.completeError(Exception('missing'));
    await tester.pumpAndSettle();
    expect(aspects, isEmpty);
    final Finder retry = find.text('插图加载失败，重试');
    expect(retry, findsOneWidget);
    final Completer<ImageInfo> recovered = prepare(first);
    await tester.tap(retry);
    await tester.pump();
    recovered.complete(ImageInfo(image: image));
    await tester.pumpAndSettle();
    expect(retry, findsNothing);
    expect(aspects, <double>[1.6]);
    expect(tester.widget<RawImage>(find.byType(RawImage)).image!.width, 80);
  });

  testWidgets('a late image cannot resize the next page', (
    WidgetTester tester,
  ) async {
    final ui.Image image = (await tester.runAsync(
      () => createTestImage(width: 32, height: 64),
    ))!;
    final ui.Image lateImage = (await tester.runAsync(
      () => createTestImage(width: 64, height: 32),
    ))!;
    final Completer<ImageInfo> previous = prepare(first);
    final Completer<ImageInfo> current = prepare(second);
    await tester.pumpWidget(page(first));
    await tester.pump();
    await tester.pumpWidget(page(second));
    await tester.pump();
    current.complete(ImageInfo(image: image));
    await tester.pump();
    previous.complete(ImageInfo(image: lateImage));
    await tester.pumpAndSettle();
    expect(aspects, <double>[.5]);
    expect(tester.widget<RawImage>(find.byType(RawImage)).image!.width, 32);
  });
}
