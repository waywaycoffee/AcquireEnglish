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

Future<String?> _maybeLoadCjkFont() async {
  const List<String> candidates = <String>[
    '/usr/share/fonts/truetype/droid/DroidSansFallbackFull.ttf',
    '/usr/share/fonts/truetype/wqy/wqy-microhei.ttc',
    r'C:\Windows\Fonts\msyh.ttc',
    r'C:\Windows\Fonts\simhei.ttf',
  ];
  for (final String path in candidates) {
    final File file = File(path);
    if (!file.existsSync()) continue;
    final Uint8List fontBytes = file.readAsBytesSync();
    final FontLoader loader = FontLoader('ConfirmCjk')
      ..addFont(Future<ByteData>.value(ByteData.sublistView(fontBytes)));
    await loader.load();
    return 'ConfirmCjk';
  }
  return null;
}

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
  // Sync write: await File IO never completes in the widget-test fake-async zone.
  out.writeAsBytesSync(bytes.buffer.asUint8List());
  expect(out.existsSync(), isTrue, reason: absolutePath);
  expect(out.lengthSync(), greaterThan(8 * 1024));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Only write PNGs when explicitly asked (local / agent). CI just pumps.
  final String? outDir = Platform.environment['CONFIRM_CAPTURE_DIR'];

  Future<void> runCapture(
    WidgetTester tester,
    Widget child,
    String fileName,
    Size size, {
    required List<Finder> smokeFinders,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    AppDesignTokens.brightness = Brightness.dark;
    // FontLoader notifies PaintingBinding after the test ends unless we only
    // load it when actually capturing PNGs.
    final String? fontFamily =
        (outDir == null || outDir.isEmpty) ? null : await _maybeLoadCjkFont();
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: Brightness.dark,
          useMaterial3: true,
          fontFamily: fontFamily,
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
    await tester.pump();
    for (final Finder finder in smokeFinders) {
      expect(finder, findsWidgets);
    }
    if (outDir == null || outDir.isEmpty) {
      return;
    }
    await _capture(tester, '$outDir${Platform.pathSeparator}$fileName');
    // Drain font-change frames scheduled by FontLoader before tearDown.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
  }

  testWidgets('capture confirm-home-study-v3.png', (WidgetTester tester) async {
    await runCapture(
      tester,
      const HomeTabConfirmPreview(tab: HomeInpageTab.study),
      'confirm-home-study-v3.png',
      const Size(390, 1120),
      smokeFinders: <Finder>[
        find.text('今日学习'),
        find.text('今日复习'),
        find.text('开始复习'),
      ],
    );
  });

  testWidgets('capture confirm-today-review-v3.png', (WidgetTester tester) async {
    await runCapture(
      tester,
      const TodayReviewFullConfirmPreview(),
      'confirm-today-review-v3.png',
      const Size(390, 1120),
      smokeFinders: <Finder>[
        find.textContaining('真正记住'),
        find.textContaining('开始今日复习'),
        find.text('坚持的痕迹'),
      ],
    );
  });
}
