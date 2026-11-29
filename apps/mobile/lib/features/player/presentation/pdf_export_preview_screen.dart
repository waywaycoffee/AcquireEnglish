import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

import '../domain/subtitle_vocab_freq.dart';
import 'widgets/study_shell_tokens.dart';

class PdfExportLine {
  const PdfExportLine({required this.english, required this.chinese});

  final String english;
  final String chinese;
}

/// 导出 PDF 预览 — AE rebrand of Xiaoying-style preview (ref-pdf-export-preview-approved).
class PdfExportPreviewScreen extends StatefulWidget {
  const PdfExportPreviewScreen({
    super.key,
    this.title = '环球资讯 · 宇航员在太空过感恩节',
    this.subtitleDate = '2026.11.27',
    this.heroAsset,
    this.lines = const <PdfExportLine>[],
    this.vocabAppendix = const <SubtitleVocabEntry>[],
  });

  static const String route = '/pdf-export-preview';

  final String title;
  final String subtitleDate;
  final String? heroAsset;
  final List<PdfExportLine> lines;

  /// 附录 · 字幕词汇（词频）— appended after the script when non-empty.
  final List<SubtitleVocabEntry> vocabAppendix;

  @override
  State<PdfExportPreviewScreen> createState() => _PdfExportPreviewScreenState();
}

class _PdfExportPreviewScreenState extends State<PdfExportPreviewScreen> {
  bool _bilingual = true;
  double _fontScale = 1.0;
  bool _exporting = false;

  List<PdfExportLine> get _lines {
    if (widget.lines.isNotEmpty) return widget.lines;
    return const <PdfExportLine>[
      PdfExportLine(
        english:
            'On this Thursday night, storms hammer both coasts from record flooding,',
        chinese: '在这个周四晚上，风暴重创东西两岸，从创纪录的洪水，',
      ),
      PdfExportLine(
        english: 'drenching parts of the northeastern U.S.',
        chinese: '到美国东北部部分地区被暴雨浸透。',
      ),
      PdfExportLine(
        english:
            'I thought I was getting away from the storm and it looks like it\'s pretty bad here too.',
        chinese: '我以为能躲开这场风暴，但看起来这里的情况也很糟。',
      ),
      PdfExportLine(
        english: 'Astronauts shared a Thanksgiving meal while floating fruit drifted by.',
        chinese: '宇航员分享感恩节餐食，水果在舱内漂浮。',
      ),
      PdfExportLine(
        english: 'Practice these lines, then export your own 爱快英语 script book.',
        chinese: '练习这些句子，然后导出你的爱快英语台词本。',
      ),
    ];
  }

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

  Future<void> _exportPdf() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      final PdfDocument document = PdfDocument();
      PdfPage page = document.pages.add();
      final PdfFont titleFont = await _cjkFont(16);
      final PdfFont bodyEn = PdfStandardFont(
        PdfFontFamily.helvetica,
        11 * _fontScale,
      );
      final PdfFont bodyCn = await _cjkFont(11 * _fontScale);
      final PdfFont metaFont = await _cjkFont(9);
      double y = 0;

      void draw(String text, PdfFont font, {double gap = 4}) {
        final double width = page.getClientSize().width;
        final Size size = font.measureString(
          text,
          layoutArea: Size(width, 400),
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

      draw('AcquireEnglish · 爱快英语台词本', titleFont, gap: 6);
      draw('${widget.title} · ${widget.subtitleDate}', metaFont, gap: 14);
      for (int i = 0; i < _lines.length; i++) {
        final PdfExportLine line = _lines[i];
        draw('${i + 1}. ${line.english}', bodyEn, gap: _bilingual ? 2 : 10);
        if (_bilingual && line.chinese.isNotEmpty) {
          draw('     ${line.chinese}', bodyCn, gap: 10);
        }
      }
      if (widget.vocabAppendix.isNotEmpty) {
        y += 8;
        draw('附录 · 字幕词汇（词频）', titleFont, gap: 8);
        for (final SubtitleVocabEntry v in widget.vocabAppendix) {
          draw(
            '${v.word}  x${v.count}'
            '${v.examTag.isEmpty ? '' : '  [${v.examTag}]'}'
            '${v.isNew ? '  *' : ''}',
            bodyEn,
            gap: 1,
          );
          if (v.gloss.isNotEmpty) {
            draw('     ${v.gloss}', bodyCn, gap: 8);
          }
        }
      }
      final List<int> bytes = await document.save();
      document.dispose();
      final Directory dir = await getTemporaryDirectory();
      final String stamp = DateTime.now().millisecondsSinceEpoch.toString();
      final File file = File('${dir.path}/ae_script_$stamp.pdf');
      await file.writeAsBytes(Uint8List.fromList(bytes), flush: true);
      if (!mounted) return;
      await SharePlus.instance.share(
        ShareParams(
          files: <XFile>[XFile(file.path, mimeType: 'application/pdf')],
          text: '爱快英语台词本 · ${widget.title}',
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('导出失败：$e')),
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _openAdjust() async {
    final StudyShellColors colors = StudyShellColors.of(context);
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: colors.card,
      showDragHandle: true,
      builder: (BuildContext sheetContext) {
        return StatefulBuilder(
          builder: (BuildContext context, StateSetter refresh) {
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Text(
                      '调整导出版式',
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                      ),
                    ),
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        '双语导出',
                        style: TextStyle(color: colors.textPrimary),
                      ),
                      value: _bilingual,
                      activeThumbColor: colors.accentOn,
                      activeTrackColor: colors.accent,
                      onChanged: (bool v) {
                        refresh(() => _bilingual = v);
                        setState(() => _bilingual = v);
                      },
                    ),
                    Text(
                      '字号 ${_fontScale.toStringAsFixed(1)}×',
                      style: TextStyle(color: colors.textSecondary),
                    ),
                    Slider(
                      value: _fontScale,
                      min: 0.8,
                      max: 1.4,
                      divisions: 6,
                      activeColor: colors.accent,
                      onChanged: (double v) {
                        refresh(() => _fontScale = v);
                        setState(() => _fontScale = v);
                      },
                    ),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: colors.accent,
                        foregroundColor: colors.accentOn,
                      ),
                      onPressed: () => Navigator.pop(sheetContext),
                      child: const Text('完成'),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final StudyShellColors colors = StudyShellColors.of(context);
    final List<PdfExportLine> body = _lines;
    final String title = widget.title;
    final String subtitleDate = widget.subtitleDate;

    return Scaffold(
      backgroundColor: colors.background,
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton(
            key: const ValueKey<String>('pdf-confirm-export'),
            style: FilledButton.styleFrom(
              backgroundColor: colors.accent,
              foregroundColor: colors.accentOn,
              minimumSize: const Size.fromHeight(50),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onPressed: _exporting ? null : _exportPdf,
            child: Text(
              _exporting ? '导出中…' : '确认导出 PDF',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
          ),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 8, 8),
              child: Row(
                children: <Widget>[
                  IconButton(
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: Icon(
                      Icons.arrow_back_rounded,
                      color: colors.textPrimary,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      '导出预览',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    key: const ValueKey<String>('pdf-adjust'),
                    onPressed: _openAdjust,
                    icon: Icon(Icons.tune_rounded, color: colors.accent, size: 18),
                    label: Text(
                      '调整',
                      style: TextStyle(
                        color: colors.accent,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                children: <Widget>[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: AspectRatio(
                      aspectRatio: 16 / 9,
                      child: Container(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: <Color>[
                              colors.surfaceRaised,
                              colors.accentSoft,
                              colors.card,
                            ],
                          ),
                        ),
                        child: Stack(
                          children: <Widget>[
                            Positioned.fill(
                              child: Icon(
                                Icons.public_rounded,
                                size: 88,
                                color: colors.accent.withValues(alpha: 0.35),
                              ),
                            ),
                            Positioned(
                              left: 12,
                              bottom: 12,
                              child: Row(
                                children: <Widget>[
                                  Container(
                                    width: 4,
                                    height: 28,
                                    color: colors.accent,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    'NEXT · Thanksgiving in Space',
                                    style: TextStyle(
                                      color: colors.textPrimary,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Positioned(
                              right: 12,
                              bottom: 12,
                              child: Text(
                                '爱快英语',
                                style: TextStyle(
                                  color: colors.accent,
                                  fontWeight: FontWeight.w900,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    title.contains(subtitleDate)
                        ? title
                        : '$title · $subtitleDate',
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 18 * _fontScale,
                      fontWeight: FontWeight.w800,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '本台词本由爱快英语自动生成 · AcquireEnglish',
                    style: TextStyle(
                      color: colors.textMuted,
                      fontSize: 12,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 18),
                  for (int i = 0; i < body.length; i++) ...<Widget>[
                    _NumberedLine(
                      colors: colors,
                      index: i + 1,
                      english: body[i].english,
                      chinese: _bilingual ? body[i].chinese : '',
                      fontScale: _fontScale,
                    ),
                    const SizedBox(height: 14),
                  ],
                  if (widget.vocabAppendix.isNotEmpty) ...<Widget>[
                    Divider(color: colors.border),
                    const SizedBox(height: 8),
                    Text(
                      '附录 · 字幕词汇（词频）',
                      key: const ValueKey<String>('pdf-vocab-appendix'),
                      style: TextStyle(
                        color: colors.accent,
                        fontSize: 16 * _fontScale,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 10),
                    for (final SubtitleVocabEntry v in widget.vocabAppendix)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              '${v.word} · 出现${v.count}次'
                              '${v.examTag.isEmpty ? '' : ' · ${v.examTag}'}'
                              '${v.isNew ? ' · 生词' : ''}',
                              style: TextStyle(
                                color: colors.textPrimary,
                                fontSize: 14 * _fontScale,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (v.gloss.isNotEmpty)
                              Text(
                                v.gloss,
                                style: TextStyle(
                                  color: colors.textSecondary,
                                  fontSize: 13 * _fontScale,
                                  height: 1.35,
                                ),
                              ),
                          ],
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NumberedLine extends StatelessWidget {
  const _NumberedLine({
    required this.colors,
    required this.index,
    required this.english,
    required this.chinese,
    this.fontScale = 1,
  });

  final StudyShellColors colors;
  final int index;
  final String english;
  final String chinese;
  final double fontScale;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SizedBox(
          width: 22,
          child: Text(
            '$index',
            style: TextStyle(
              color: colors.textMuted,
              fontSize: 12 * fontScale,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        Expanded(
          child: RichText(
            text: TextSpan(
              children: <InlineSpan>[
                TextSpan(
                  text: english,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 14 * fontScale,
                    height: 1.45,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (chinese.isNotEmpty) ...<InlineSpan>[
                  const TextSpan(text: '  '),
                  TextSpan(
                    text: chinese,
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 14 * fontScale,
                      height: 1.45,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}
