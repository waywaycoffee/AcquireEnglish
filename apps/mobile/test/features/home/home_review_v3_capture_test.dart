import 'dart:io';
import 'dart:ui' as ui;

import 'package:common_learn_english/features/home/presentation/home_inpage_tabs.dart';
import 'package:common_learn_english/features/player/presentation/widgets/study_shell_tokens.dart';
import 'package:common_learn_english/features/review_hub/presentation/today_review_confirm_preview.dart';
import 'package:common_learn_english/features/shared/presentation/pad/app_design_tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _capture(WidgetTester tester, String absolutePath) async {
  await tester.pump(const Duration(milliseconds: 16));
  final Finder finder = find.byKey(const ValueKey<String>('confirm-capture'));
  final RenderObject? renderObject = tester.element(finder).renderObject;
  if (renderObject is! RenderRepaintBoundary) {
    fail('Expected RepaintBoundary for $absolutePath');
  }
  final ByteData? bytes = await tester.runAsync<ByteData?>(() async {
    final ui.Image image = await renderObject.toImage();
    final ByteData? data =
        await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data;
  });
  if (bytes == null) fail('Failed to encode PNG for $absolutePath');
  final File out = File(absolutePath);
  out.parent.createSync(recursive: true);
  out.writeAsBytesSync(bytes.buffer.asUint8List());
  expect(out.existsSync(), isTrue, reason: absolutePath);
  expect(out.lengthSync(), greaterThan(8 * 1024));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const String outDir = '/tmp/confirm-pngs';

  Future<void> runCapture(
    WidgetTester tester,
    Widget child,
    String fileName,
    Size size,
  ) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    AppDesignTokens.brightness = Brightness.dark;
    final Uint8List fontBytes = File(
      '/usr/share/fonts/truetype/droid/DroidSansFallbackFull.ttf',
    ).readAsBytesSync();
    final FontLoader loader = FontLoader('DroidSansFallback')
      ..addFont(Future<ByteData>.value(ByteData.sublistView(fontBytes)));
    await loader.load();
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: Brightness.dark,
          useMaterial3: true,
          fontFamily: 'DroidSansFallback',
          scaffoldBackgroundColor: StudyShellColors.dark.background,
        ),
        home: MediaQuery(
          data: MediaQueryData(size: size),
          child: Center(
            child: SizedBox(
              width: size.width,
              height: size.height,
              child: RepaintBoundary(
                key: const ValueKey<String>('confirm-capture'),
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
    await _capture(tester, '$outDir/$fileName');
  }

  testWidgets('capture confirm-home-study-v3.png', (WidgetTester tester) async {
    await runCapture(
      tester,
      const HomeTabConfirmPreview(tab: HomeInpageTab.study),
      'confirm-home-study-v3.png',
      const Size(390, 1120),
    );
  });

  testWidgets('capture confirm-today-review-v3.png', (WidgetTester tester) async {
    await runCapture(
      tester,
      const TodayReviewFullConfirmPreview(),
      'confirm-today-review-v3.png',
      const Size(390, 1120),
    );
  });
}
