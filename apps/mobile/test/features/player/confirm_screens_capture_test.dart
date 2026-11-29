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

Future<void> _capture(
  WidgetTester tester,
  String absolutePath,
) async {
  await tester.pump(const Duration(milliseconds: 16));
  final Finder finder = find.byKey(const ValueKey<String>('confirm-capture'));
  final Element element = tester.element(finder);
  final RenderObject? renderObject = element.renderObject;
  if (renderObject is! RenderRepaintBoundary) {
    fail('Expected RepaintBoundary for $absolutePath');
  }
  final ByteData? bytes = await tester.runAsync<ByteData?>(() async {
    final ui.Image image = await renderObject.toImage(pixelRatio: 2);
    final ByteData? data =
        await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data;
  });
  if (bytes == null) {
    fail('Failed to encode PNG for $absolutePath');
  }
  final File out = File(absolutePath);
  out.parent.createSync(recursive: true);
  out.writeAsBytesSync(bytes.buffer.asUint8List());
  expect(out.existsSync(), isTrue, reason: absolutePath);
  expect(out.lengthSync(), greaterThan(2 * 1024));
}

Widget _phoneShell({required Widget child}) {
  AppDesignTokens.brightness = Brightness.dark;
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      brightness: Brightness.dark,
      useMaterial3: true,
      scaffoldBackgroundColor: StudyShellColors.dark.background,
    ),
    home: MediaQuery(
      data: const MediaQueryData(
        size: Size(390, 844),
        // Disable text scaling / bold that can stall layout.
        boldText: false,
      ),
      child: ColoredBox(
        color: StudyShellColors.dark.background,
        child: Center(
          child: SizedBox(
            width: 390,
            height: 844,
            child: RepaintBoundary(
              key: const ValueKey<String>('confirm-capture'),
              child: child,
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final String? outDir = Platform.environment['CONFIRM_CAPTURE_DIR'];

  Future<void> runCapture(
    WidgetTester tester,
    Widget child,
    String fileName,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_phoneShell(child: child));
    await tester.pump();
    if (outDir == null || outDir.isEmpty) {
      return;
    }
    await _capture(tester, '$outDir${Platform.pathSeparator}$fileName');
  }

  testWidgets('capture confirm-learn-player-merged.png', (
    WidgetTester tester,
  ) async {
    await runCapture(
      tester,
      const MergedLearnPlayerPreview(),
      'confirm-learn-player-merged.png',
    );
  });

  testWidgets('capture confirm-script-book.png', (WidgetTester tester) async {
    await runCapture(tester, const ScriptBookScreen(), 'confirm-script-book.png');
  });

  testWidgets('capture confirm-pdf-export-preview.png', (
    WidgetTester tester,
  ) async {
    await runCapture(
      tester,
      const PdfExportPreviewScreen(),
      'confirm-pdf-export-preview.png',
    );
  });

  testWidgets('capture confirm-local-files-import.png', (
    WidgetTester tester,
  ) async {
    await runCapture(
      tester,
      const _LocalFilesConfirmTwin(),
      'confirm-local-files-import.png',
    );
  });

  testWidgets('capture confirm-home-study.png', (WidgetTester tester) async {
    await runCapture(
      tester,
      const HomeTabConfirmPreview(tab: HomeInpageTab.study),
      'confirm-home-study.png',
    );
  });

  testWidgets('capture confirm-home-recommend.png', (WidgetTester tester) async {
    await runCapture(
      tester,
      const HomeTabConfirmPreview(tab: HomeInpageTab.recommend),
      'confirm-home-recommend.png',
    );
  });

  testWidgets('capture confirm-home-settings.png', (WidgetTester tester) async {
    await runCapture(
      tester,
      const HomeTabConfirmPreview(tab: HomeInpageTab.settings),
      'confirm-home-settings.png',
    );
  });
}

class _LocalFilesConfirmTwin extends StatelessWidget {
  const _LocalFilesConfirmTwin();

  @override
  Widget build(BuildContext context) {
    final StudyShellColors colors = StudyShellColors.dark;
    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(Icons.arrow_back_rounded, color: colors.accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '本地文件',
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        '管理本地视频与字幕文件',
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.create_new_folder_outlined, color: colors.accent),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: colors.card,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: colors.border),
              ),
              child: Column(
                children: <Widget>[
                  Icon(Icons.cloud_upload_rounded, color: colors.accent, size: 36),
                  const SizedBox(height: 8),
                  Text(
                    '导入文件链接',
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    decoration: BoxDecoration(
                      color: colors.accent,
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
            const SizedBox(height: 14),
            Text(
              '全部文件 · 视频 · 字幕',
              style: TextStyle(
                color: colors.accent,
                fontWeight: FontWeight.w700,
              ),
            ),
            for (final String name in <String>[
              '演示视频.mp4',
              '演示视频.srt',
              'Friends.S01E01.mp4',
            ])
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Text(
                  name.endsWith('mp4') ? 'MP4' : 'SRT',
                  style: TextStyle(
                    color: colors.accent,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                title: Text(
                  name,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
