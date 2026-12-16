import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Rect, Size;

import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

import '../domain/tap_picture_book.dart';
import '../domain/tap_picture_book_export.dart';

class TapPictureBookExportFile {
  const TapPictureBookExportFile({
    required this.bytes,
    required this.name,
    required this.mimeType,
    this.companion,
  });

  final Uint8List bytes;
  final String name;
  final String mimeType;
  final TapPictureBookExportFile? companion;
}

/// Builds shareable PDF / TXT / JSON from a loaded tapbook package.
class TapPictureBookExportService {
  Future<PdfFont> _cjkFont(double size) async {
    try {
      final ByteData data = await rootBundle.load(
        'assets/fonts/ZCOOLKuaiLe-Regular.ttf',
      );
      return PdfTrueTypeFont(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        size,
      );
    } catch (_) {
      return PdfStandardFont(PdfFontFamily.helvetica, size);
    }
  }

  Future<Uint8List> _pdfFromLines({
    required String title,
    required List<String> lines,
  }) async {
    final PdfDocument document = PdfDocument();
    PdfPage page = document.pages.add();
    final PdfFont titleFont = await _cjkFont(16);
    final PdfFont bodyFont = await _cjkFont(11);
    final PdfFont enFont = PdfStandardFont(PdfFontFamily.helvetica, 11);
    double y = 0;

    void draw(String text, PdfFont font, {double gap = 6}) {
      final double width = page.getClientSize().width;
      final Size size = font.measureString(
        text,
        layoutArea: Size(width, 480),
      );
      if (y + size.height > page.getClientSize().height - 24) {
        page = document.pages.add();
        y = 0;
      }
      page.graphics.drawString(
        text,
        font,
        bounds: Rect.fromLTWH(0, y, width, size.height + 4),
      );
      y += size.height + gap;
    }

    draw(title, titleFont, gap: 12);
    for (final String line in lines) {
      final bool mostlyAscii = RegExp(r'^[\x00-\x7F\s\[\]·—–-]+$').hasMatch(line);
      draw(line, mostlyAscii ? enFont : bodyFont);
    }
    final List<int> bytes = await document.save();
    document.dispose();
    return Uint8List.fromList(bytes);
  }

  Future<TapPictureBookExportFile> build(
    TapPictureBookMedia book,
    TapPictureBookExportKind kind,
  ) async {
    final String stamp = DateTime.now().millisecondsSinceEpoch.toString();
    final String safeTitle = book.title.trim().isEmpty
        ? book.bookId
        : book.title.trim().replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');

    switch (kind) {
      case TapPictureBookExportKind.book:
        final List<String> lines = <String>[
          '爱快英语 · 绘本导出',
          book.title,
          '级别：${book.level}',
          '',
          for (final TapPicturePage page in book.pages) ...<String>[
            '— 第 ${page.index} 页 —',
            if (page.enText.trim().isNotEmpty) page.enText.trim(),
            if (page.zhText.trim().isNotEmpty) page.zhText.trim(),
            if (page.imageUrl.trim().isNotEmpty)
              '[插画链接] ${page.imageUrl.trim()}',
            '',
          ],
        ];
        final Uint8List pdf = await _pdfFromLines(
          title: '绘本 · $safeTitle',
          lines: lines,
        );
        return TapPictureBookExportFile(
          bytes: pdf,
          name: 'ae-tapbook-$safeTitle-$stamp.pdf',
          mimeType: 'application/pdf',
        );

      case TapPictureBookExportKind.knowledge:
        final String text = TapPictureBookExportBuilder.knowledgeText(book);
        final Uint8List pdf = await _pdfFromLines(
          title: '知识点 · $safeTitle',
          lines: text.split('\n'),
        );
        final List<int> txt = utf8.encode(text);
        return TapPictureBookExportFile(
          bytes: pdf,
          name: 'ae-tapbook-knowledge-$safeTitle-$stamp.pdf',
          mimeType: 'application/pdf',
          companion: TapPictureBookExportFile(
            bytes: Uint8List.fromList(
              <int>[0xEF, 0xBB, 0xBF, ...txt],
            ),
            name: 'ae-tapbook-knowledge-$safeTitle-$stamp.txt',
            mimeType: 'text/plain',
          ),
        );

      case TapPictureBookExportKind.quiz:
        final List<TapBookQuizItem> items =
            TapPictureBookExportBuilder.quizItems(book);
        final List<String> lines = <String>[
          '爱快英语 · 绘本题目',
          book.title,
          '级别：${book.level}',
          '',
          if (items.isEmpty) '暂无可生成题目（本书页句或词汇不足）。',
          for (int i = 0; i < items.length; i++) ...<String>[
            'Q${i + 1}. ${items[i].prompt.replaceAll('\n', ' ')}',
            for (int o = 0; o < items[i].options.length; o++)
              '  ${String.fromCharCode(65 + o)}. ${items[i].options[o]}',
            '',
          ],
          if (items.isNotEmpty) '核对答案',
          for (int i = 0; i < items.length; i++) ...<String>[
            'Q${i + 1}   ${String.fromCharCode(65 + items[i].answerIndex)}',
            if (items[i].evidence case final String line) line,
            '',
          ],
        ];
        final Uint8List pdf = await _pdfFromLines(
          title: '题目 · $safeTitle',
          lines: lines,
        );
        final String json = TapPictureBookExportBuilder.quizJson(book);
        return TapPictureBookExportFile(
          bytes: pdf,
          name: 'ae-tapbook-quiz-$safeTitle-$stamp.pdf',
          mimeType: 'application/pdf',
          companion: TapPictureBookExportFile(
            bytes: Uint8List.fromList(utf8.encode(json)),
            name: 'ae-tapbook-quiz-$safeTitle-$stamp.json',
            mimeType: 'application/json',
          ),
        );
    }
  }

  Future<void> share(
    TapPictureBookExportFile file, {
    Rect? origin,
    String? subject,
  }) async {
    final Directory dir = await getTemporaryDirectory();
    final List<XFile> files = <XFile>[];
    Future<void> writeOne(TapPictureBookExportFile f) async {
      final File out = File('${dir.path}/${f.name}');
      await out.writeAsBytes(f.bytes, flush: true);
      files.add(XFile(out.path, mimeType: f.mimeType, name: f.name));
    }

    await writeOne(file);
    if (file.companion != null) {
      await writeOne(file.companion!);
    }
    await SharePlus.instance.share(
      ShareParams(
        files: files,
        subject: subject,
        sharePositionOrigin: origin,
      ),
    );
  }
}
