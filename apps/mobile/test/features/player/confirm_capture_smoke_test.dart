import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:common_learn_english/features/home/presentation/home_inpage_tabs.dart';
import 'package:common_learn_english/features/player/presentation/merged_learn_player_preview.dart';
import 'package:common_learn_english/features/player/presentation/pdf_export_preview_screen.dart';
import 'package:common_learn_english/features/player/presentation/script_book_screen.dart';
import 'package:common_learn_english/features/player/presentation/widgets/study_shell_tokens.dart';
import 'package:common_learn_english/features/shared/presentation/pad/app_design_tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _writePng(
  WidgetTester tester,
  String absolutePath,
) async {
  await tester.pump(const Duration(milliseconds: 16));
  final RenderRepaintBoundary boundary = tester.renderObject(
    find.byKey(const ValueKey<String>('cap')),
  ) as RenderRepaintBoundary;

  // toImage + file IO must run outside the fake-async zone or they hang forever.
  final ByteData? bytes = await tester.runAsync<ByteData?>(() async {
    final ui.Image image = await boundary.toImage(pixelRatio: 2);
    final ByteData? data =
        await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data;
  });
  if (bytes == null) {
    throw StateError('PNG encode failed for $absolutePath');
  }

  final File out = File(absolutePath);
  out.parent.createSync(recursive: true);
  out.writeAsBytesSync(bytes.buffer.asUint8List());
  expect(out.lengthSync(), greaterThan(1000), reason: absolutePath);
  // ignore: avoid_print
  print('WROTE $absolutePath (${out.lengthSync()} bytes)');
}

Widget _shell(Widget child) {
  AppDesignTokens.brightness = Brightness.dark;
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      brightness: Brightness.dark,
      useMaterial3: true,
      scaffoldBackgroundColor: StudyShellColors.dark.background,
    ),
    home: MediaQuery(
      data: const MediaQueryData(size: Size(390, 844)),
      child: SizedBox(
        width: 390,
        height: 844,
        child: RepaintBoundary(
          key: const ValueKey<String>('cap'),
          child: child,
        ),
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // PNG write is local/agent only. CI pumps without capturing so fake-async
  // File IO cannot hang the suite for 10 minutes per test.
  final String? outDir = Platform.environment['CONFIRM_CAPTURE_DIR'];

  Future<void> shot(WidgetTester tester, Widget child, String name) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_shell(child));
    await tester.pump();
    if (outDir == null || outDir.isEmpty) {
      return;
    }
    await _writePng(tester, '$outDir${Platform.pathSeparator}$name');
  }

  testWidgets('confirm-home-study', (tester) async {
    await shot(
      tester,
      const HomeTabConfirmPreview(tab: HomeInpageTab.study),
      'confirm-home-study.png',
    );
  });

  testWidgets('confirm-home-recommend', (tester) async {
    await shot(
      tester,
      const HomeTabConfirmPreview(tab: HomeInpageTab.recommend),
      'confirm-home-recommend.png',
    );
  });

  testWidgets('confirm-home-settings', (tester) async {
    await shot(
      tester,
      const HomeTabConfirmPreview(tab: HomeInpageTab.settings),
      'confirm-home-settings.png',
    );
  });

  testWidgets('confirm-learn-player-merged', (tester) async {
    await shot(
      tester,
      const MergedLearnPlayerPreview(),
      'confirm-learn-player-merged.png',
    );
  });

  testWidgets('confirm-script-book', (tester) async {
    await shot(tester, const ScriptBookScreen(), 'confirm-script-book.png');
  });

  testWidgets('confirm-pdf-export-preview', (tester) async {
    await shot(
      tester,
      const PdfExportPreviewScreen(),
      'confirm-pdf-export-preview.png',
    );
  });

  testWidgets('confirm-local-files-import', (tester) async {
    await shot(tester, const _LocalFilesTwin(), 'confirm-local-files-import.png');
  });
}

class _LocalFilesTwin extends StatelessWidget {
  const _LocalFilesTwin();

  @override
  Widget build(BuildContext context) {
    final StudyShellColors c = StudyShellColors.dark;
    return Scaffold(
      backgroundColor: c.background,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: <Widget>[
            Text(
              '本地文件',
              style: TextStyle(
                color: c.textPrimary,
                fontSize: 20,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: c.card,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: c.border),
              ),
              child: Column(
                children: <Widget>[
                  Icon(Icons.cloud_upload_rounded, color: c.accent, size: 36),
                  const SizedBox(height: 8),
                  Text(
                    '导入文件链接',
                    style: TextStyle(
                      color: c.textPrimary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    decoration: BoxDecoration(
                      color: c.accent,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Center(
                      child: Text(
                        '导入',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            for (final String n in <String>['演示视频.mp4', '演示视频.srt'])
              ListTile(
                title: Text(n, style: TextStyle(color: c.textPrimary)),
              ),
          ],
        ),
      ),
    );
  }
}
