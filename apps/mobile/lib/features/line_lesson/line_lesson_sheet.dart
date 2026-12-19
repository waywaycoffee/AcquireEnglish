import 'package:flutter/material.dart';

import '../shared/presentation/pad/app_design_tokens.dart';
import 'line_lesson_catalog.dart';

const Color linePatternFill = Color(0x40FFC800);
const Color linePatternInk = Color(0xFFE0A800);

Future<void> showLineLesson(BuildContext context, String text) async {
  await LineLessonCatalog.ensureLoaded();
  if (!context.mounted) return;
  final LineLessonCatalog catalog = LineLessonCatalog.current;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppDesignTokens.appWhite,
    showDragHandle: true,
    builder: (BuildContext sheetContext) {
      return LineLessonSheet(match: catalog.matchSentence(text));
    },
  );
}

Future<void> showPageLineLesson(BuildContext context, String page) async {
  await LineLessonCatalog.ensureLoaded();
  if (!context.mounted) return;
  final List<LineMatch> hits = LineLessonCatalog.current.matchPage(page);
  if (hits.isEmpty) {
    final String excerpt = page.trim();
    final String clipped =
        excerpt.length > 240 ? excerpt.substring(0, 240) : excerpt;
    await showLineLesson(context, clipped);
    return;
  }
  if (hits.length == 1) {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppDesignTokens.appWhite,
      showDragHandle: true,
      builder: (_) => LineLessonSheet(match: hits.single),
    );
    return;
  }
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: AppDesignTokens.appWhite,
    showDragHandle: true,
    builder: (BuildContext sheetContext) {
      return SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: <Widget>[
            const ListTile(
              title: Text(
                '这一页对上的关键句型',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
            for (final LineMatch hit in hits)
              ListTile(
                title: Text(hit.primary?.pattern.name ?? hit.sentence),
                subtitle: Text(
                  hit.sentence,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    backgroundColor: AppDesignTokens.appWhite,
                    showDragHandle: true,
                    builder: (_) => LineLessonSheet(match: hit),
                  );
                },
              ),
          ],
        ),
      );
    },
  );
}

class LineLessonSheet extends StatefulWidget {
  const LineLessonSheet({required this.match, super.key});

  final LineMatch match;

  @override
  State<LineLessonSheet> createState() => _LineLessonSheetState();
}

class _LineLessonSheetState extends State<LineLessonSheet> {
  final TextEditingController _answer = TextEditingController();
  bool? _correct;

  @override
  void dispose() {
    _answer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final LineMatch match = widget.match;
    final LinePatternHit? hit = match.primary;
    final LineTransform? quiz = match.quiz;
    final double bottom = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottom),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              '词句解析',
              style: TextStyle(
                color: AppDesignTokens.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 10),
            _HighlightedLine(text: match.sentence, ranges: _ranges(match)),
            const SizedBox(height: 12),
            if (match.glosses.isEmpty)
              Text(
                '这句没有收录中的词条。',
                style: TextStyle(color: AppDesignTokens.textSecondary),
              )
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  for (final LineGloss gloss in match.glosses)
                    Chip(
                      label: Text(
                        '${gloss.word} · ${gloss.pos} · ${gloss.cefr}  ${gloss.gloss}',
                      ),
                      backgroundColor: AppDesignTokens.softGray,
                      side: BorderSide(color: AppDesignTokens.borderGray),
                      labelStyle: TextStyle(color: AppDesignTokens.textPrimary),
                    ),
                ],
              ),
            if (hit != null) ...<Widget>[
              const SizedBox(height: 16),
              Text(
                '${hit.pattern.name} · ${hit.pattern.level}',
                style: TextStyle(
                  color: AppDesignTokens.textPrimary,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                hit.pattern.explain,
                style: TextStyle(color: AppDesignTokens.textPrimary, height: 1.4),
              ),
            ],
            if (quiz != null) ...<Widget>[
              const SizedBox(height: 16),
              Text(
                '怎么转换',
                style: TextStyle(
                  color: AppDesignTokens.textPrimary,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                quiz.method,
                style: TextStyle(color: AppDesignTokens.textPrimary, height: 1.4),
              ),
              const SizedBox(height: 8),
              Text(
                quiz.from,
                style: TextStyle(color: AppDesignTokens.textSecondary),
              ),
              Text(
                quiz.to,
                style: TextStyle(
                  color: AppDesignTokens.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                quiz.prompt,
                style: TextStyle(color: AppDesignTokens.textPrimary),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _answer,
                style: TextStyle(color: AppDesignTokens.textPrimary),
                decoration: InputDecoration(
                  hintText: '写出转换后的句子',
                  filled: true,
                  fillColor: AppDesignTokens.softGray,
                ),
                onSubmitted: (_) => _check(quiz.answer),
              ),
              const SizedBox(height: 8),
              FilledButton(
                onPressed: () => _check(quiz.answer),
                child: const Text('看对不对'),
              ),
              if (_correct != null) ...<Widget>[
                const SizedBox(height: 8),
                Text(
                  _correct! ? '对了。' : '还不一样。参考：${quiz.answer}',
                  style: TextStyle(
                    color: _correct!
                        ? AppDesignTokens.brandGreenDark
                        : AppDesignTokens.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  List<LineCueRange> _ranges(LineMatch match) => <LineCueRange>[
    for (final LinePatternHit hit in match.patterns) ...hit.ranges,
  ];

  void _check(String expected) {
    setState(() {
      _correct = LineLessonCatalog.answersMatch(_answer.text, expected);
    });
  }
}

class _HighlightedLine extends StatelessWidget {
  const _HighlightedLine({required this.text, required this.ranges});

  final String text;
  final List<LineCueRange> ranges;

  @override
  Widget build(BuildContext context) {
    if (text.isEmpty) return const SizedBox.shrink();
    final List<InlineSpan> spans = <InlineSpan>[];
    int cursor = 0;
    final List<LineCueRange> ordered = List<LineCueRange>.of(ranges)
      ..sort((LineCueRange a, LineCueRange b) => a.start.compareTo(b.start));
    for (final LineCueRange range in ordered) {
      final int start = range.start.clamp(0, text.length);
      final int end = range.end.clamp(start, text.length);
      if (start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, start)));
      }
      if (end > start) {
        spans.add(
          TextSpan(
            text: text.substring(start, end),
            style: const TextStyle(
              backgroundColor: linePatternFill,
              fontWeight: FontWeight.w800,
            ),
          ),
        );
      }
      cursor = end;
    }
    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor)));
    }
    return Text.rich(
      TextSpan(
        style: TextStyle(
          color: AppDesignTokens.textPrimary,
          fontSize: 16,
          height: 1.4,
        ),
        children: spans,
      ),
    );
  }
}
