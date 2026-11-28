import 'package:flutter/material.dart';

import 'widgets/study_shell_tokens.dart';

class PdfExportLine {
  const PdfExportLine({required this.english, required this.chinese});

  final String english;
  final String chinese;
}

/// 导出 PDF 预览 — AE rebrand of Xiaoying-style preview (ref-pdf-export-preview-approved).
class PdfExportPreviewScreen extends StatelessWidget {
  const PdfExportPreviewScreen({
    super.key,
    this.title = '环球资讯 · 宇航员在太空过感恩节',
    this.subtitleDate = '2026.11.27',
    this.heroAsset,
    this.lines = const <PdfExportLine>[],
  });

  static const String route = '/pdf-export-preview';

  final String title;
  final String subtitleDate;
  final String? heroAsset;
  final List<PdfExportLine> lines;

  List<PdfExportLine> get _lines {
    if (lines.isNotEmpty) return lines;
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

  @override
  Widget build(BuildContext context) {
    final StudyShellColors colors = StudyShellColors.of(context);
    final List<PdfExportLine> body = _lines;

    return Scaffold(
      backgroundColor: colors.background,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('调整导出版式（字号 / 双语 / 封面）')),
          );
        },
        backgroundColor: colors.surfaceRaised,
        foregroundColor: colors.textPrimary,
        icon: Icon(Icons.tune_rounded, color: colors.accent),
        label: Text(
          'Adjust',
          style: TextStyle(
            color: colors.textPrimary,
            fontWeight: FontWeight.w800,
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
                  TextButton(
                    onPressed: () {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('已开始导出 PDF（爱快英语）')),
                      );
                    },
                    child: Text(
                      '导出',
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
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 88),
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
                      fontSize: 18,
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
                      chinese: body[i].chinese,
                    ),
                    const SizedBox(height: 14),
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
  });

  final StudyShellColors colors;
  final int index;
  final String english;
  final String chinese;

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
              fontSize: 12,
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
                    fontSize: 14,
                    height: 1.45,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const TextSpan(text: '  '),
                TextSpan(
                  text: chinese,
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 14,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
