import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../reading/data/reading_gloss.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../words/data/offline_word_dictionary.dart';
import '../../words/presentation/learner_level_provider.dart';
import '../domain/subtitle_vocab_freq.dart';
import 'pdf_export_preview_screen.dart';
import 'player_mock_state.dart';
import 'subtitle_vocab_freq_screen.dart';
import 'subtitle_vocab_loader.dart';
import 'widgets/study_shell_tokens.dart';

/// 台词本 — AE charcoal+coral (approved Script Book mock).
/// No bottom tab bar; pushed over the player / shell.
class ScriptBookScreen extends StatefulWidget {
  const ScriptBookScreen({
    super.key,
    this.courseTitle = 'The Crown',
    this.episodeTitle = 'Episode 1',
    this.courseTitleZh = '王冠',
    this.episodeTitleZh = '第1集',
    this.coverPath,
    this.canEdit = false,
    this.lines = const <PlayerSubtitleLine>[],
  });

  static const String route = '/script-book';
  static const String heroAsset = 'assets/img/player/script_book_hero.png';

  final bool canEdit;
  final String courseTitle;
  final String episodeTitle;
  final String courseTitleZh;
  final String episodeTitleZh;

  /// Video cover for PDF export preview hero.
  final String? coverPath;
  final List<PlayerSubtitleLine> lines;

  @override
  State<ScriptBookScreen> createState() => _ScriptBookScreenState();
}

class _ScriptBookScreenState extends State<ScriptBookScreen> {
  final TextEditingController _search = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    _search.addListener(() {
      final String next = _search.text;
      if (next == _query) return;
      setState(() => _query = next);
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<_ScriptLine> get _demoLines {
    if (widget.lines.isNotEmpty) {
      return widget.lines
          .asMap()
          .entries
          .map(
            (MapEntry<int, PlayerSubtitleLine> e) => _ScriptLine(
              index: e.key + 1,
              english: e.value.english,
              chinese: e.value.chinese,
              startMs: e.value.startMs,
              endMs: e.value.endMs,
            ),
          )
          .toList(growable: false);
    }
    return const <_ScriptLine>[
      _ScriptLine(index: 1, english: 'Are you nervous?', chinese: '你紧张吗？'),
      _ScriptLine(
        index: 2,
        english: 'Of course I am. Who wouldn\'t be?',
        chinese: '当然紧张。谁不会紧张呢？',
      ),
      _ScriptLine(
        index: 3,
        english:
            'You never really understand someone until you walk in their shoes.',
        chinese: '你永远无法真正理解一个人，除非你设身处地。',
      ),
      _ScriptLine(
        index: 4,
        english:
            'I think the most important thing is to keep learning every day.',
        chinese: '我认为最重要的是每天坚持学习。',
      ),
      _ScriptLine(
        index: 5,
        english: 'Practice makes progress, not perfection.',
        chinese: '练习带来进步，而非完美。',
      ),
      _ScriptLine(
        index: 6,
        english: 'Shall we begin with the first scene?',
        chinese: '我们从第一个场景开始好吗？',
      ),
      _ScriptLine(
        index: 7,
        english: 'Listen carefully and repeat after me.',
        chinese: '仔细听，然后跟我读。',
      ),
      _ScriptLine(
        index: 8,
        english: 'That\'s a useful phrase for daily conversation.',
        chinese: '这是日常对话里很有用的表达。',
      ),
      _ScriptLine(
        index: 9,
        english: 'Don\'t worry about mistakes — they help you learn.',
        chinese: '别担心犯错——错误能帮你学习。',
      ),
      _ScriptLine(
        index: 10,
        english: 'Let\'s mark the difficult words for later review.',
        chinese: '我们把难词标出来，稍后再复习。',
      ),
      _ScriptLine(
        index: 11,
        english: 'Ready for a short dictation?',
        chinese: '准备好做一小段听写了吗？',
      ),
      _ScriptLine(
        index: 12,
        english: 'Great work. Export the script when you finish.',
        chinese: '做得好。完成后可以导出台词本。',
      ),
    ];
  }

  List<_ScriptLine> get _filtered {
    final String q = _query.trim().toLowerCase();
    if (q.isEmpty) return _demoLines;
    return _demoLines
        .where(
          (_ScriptLine line) =>
              line.english.toLowerCase().contains(q) ||
              line.chinese.contains(_query.trim()),
        )
        .toList(growable: false);
  }

  static String _stamp(_ScriptLine line) {
    final int ms = line.startMs ?? (line.index - 1) * 4000;
    final int s = ms ~/ 1000;
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(s ~/ 3600)}:${two((s % 3600) ~/ 60)}:${two(s % 60)}';
  }

  List<PlayerSubtitleLine> get _playerLines {
    if (widget.lines.isNotEmpty) return widget.lines;
    return _demoLines
        .map(
          (_ScriptLine l) => PlayerSubtitleLine(
            startTime: _stamp(l),
            english: l.english,
            chinese: l.chinese,
            startMs: l.startMs ?? (l.index - 1) * 4000,
            endMs: (l.startMs ?? (l.index - 1) * 4000) + 3500,
          ),
        )
        .toList(growable: false);
  }

  String get _titleEn {
    final String course = widget.courseTitle.trim();
    final String episode = widget.episodeTitle.trim();
    if (course.isEmpty) return episode.isEmpty ? 'Script Book' : episode;
    if (episode.isEmpty || episode == 'Episode') return course;
    return '$course – $episode';
  }

  String get _titleZh {
    final String course = widget.courseTitleZh.trim().isNotEmpty
        ? widget.courseTitleZh.trim()
        : widget.courseTitle.trim();
    final String episode = widget.episodeTitleZh.trim().isNotEmpty
        ? widget.episodeTitleZh.trim()
        : widget.episodeTitle.trim();
    if (course.isEmpty) return episode;
    if (episode.isEmpty || episode == course) return course;
    return '$course – $episode';
  }

  void _openVocab() {
    unawaited(
      openSubtitleVocabFreqScreen(
        context,
        title: _titleZh,
        lines: _playerLines,
      ),
    );
  }

  Future<void> _openPdf(List<_ScriptLine> lines) async {
    List<SubtitleVocabEntry> vocab = const <SubtitleVocabEntry>[];
    try {
      final ProviderContainer container = ProviderScope.containerOf(
        context,
        listen: false,
      );
      final ReadingFrequencyLexicon lexicon = await container.read(
        readingFrequencyLexiconProvider.future,
      );
      vocab = await buildSubtitleVocabAsync(
        lexicon: lexicon,
        dictionary: container.read(offlineWordDictionaryProvider),
        threshold: container.read(adaptiveReadingFreqThresholdProvider),
        englishLines: _demoLines.map((_ScriptLine l) => l.english),
      );
    } catch (_) {
      // No ProviderScope (previews) or offline data missing → no appendix.
    }
    if (!mounted) return;
    final String videoTitle = () {
      final String episode = widget.episodeTitleZh.trim().isNotEmpty
          ? widget.episodeTitleZh.trim()
          : widget.episodeTitle.trim();
      final String course = widget.courseTitleZh.trim().isNotEmpty
          ? widget.courseTitleZh.trim()
          : widget.courseTitle.trim();
      if (episode.isNotEmpty &&
          episode != '本集' &&
          !episode.startsWith('第 ') &&
          episode != 'Episode' &&
          episode != course) {
        return episode;
      }
      if (course.isNotEmpty) return course;
      return episode.isNotEmpty ? episode : '爱快英语台词本';
    }();
    final String stamp = () {
      final DateTime now = DateTime.now();
      final String m = now.month.toString().padLeft(2, '0');
      final String d = now.day.toString().padLeft(2, '0');
      return '${now.year}.$m.$d';
    }();
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => PdfExportPreviewScreen(
          title: videoTitle,
          subtitleDate: stamp,
          coverPath: widget.coverPath,
          lines: lines
              .map(
                (_ScriptLine l) =>
                    PdfExportLine(english: l.english, chinese: l.chinese),
              )
              .toList(growable: false),
          vocabAppendix: vocab.take(40).toList(growable: false),
        ),
      ),
    );
  }

  Future<void> _openFilter() async {
    final StudyShellColors colors = StudyShellColors.of(context);
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: colors.card,
      showDragHandle: true,
      builder: (BuildContext sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  '筛选台词',
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 8),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.list_alt_rounded, color: colors.accent),
                  title: Text(
                    '全部台词',
                    style: TextStyle(color: colors.textPrimary),
                  ),
                  onTap: () {
                    _search.clear();
                    setState(() => _query = '');
                    Navigator.pop(sheetContext);
                  },
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.edit_note_rounded, color: colors.accent),
                  title: Text(
                    '听写练习',
                    style: TextStyle(color: colors.textPrimary),
                  ),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    Navigator.of(context).pop('dictation');
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final StudyShellColors colors = StudyShellColors.of(context);
    final List<_ScriptLine> lines = _filtered;
    const Color vocabGreen = Color(0xFF2E9B4F);
    const Color pdfRed = Color(0xFFD94B45);
    final Color coral = colors.accent;

    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 12, 0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  IconButton(
                    tooltip: '返回',
                    onPressed: () => context.pop(),
                    icon: Icon(
                      Icons.arrow_back_rounded,
                      color: colors.textPrimary,
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            'AcquireEnglish',
                            style: TextStyle(
                              color: coral,
                              fontFamily: 'Fredoka',
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              height: 1.1,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Script Book',
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontFamily: 'Fredoka',
                              fontSize: 28,
                              fontWeight: FontWeight.w700,
                              height: 1.05,
                            ),
                          ),
                          Text(
                            '台词本',
                            style: TextStyle(
                              color: coral,
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              height: 1.2,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (widget.canEdit && widget.lines.isNotEmpty)
                    IconButton(
                      tooltip: '手工改字幕',
                      onPressed: () => Navigator.of(context).pop('edit'),
                      icon: Icon(
                        Icons.edit_note_rounded,
                        color: colors.textPrimary,
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.only(top: 4, right: 4),
                    child: Image.asset(
                      ScriptBookScreen.heroAsset,
                      width: 96,
                      height: 72,
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) => Icon(
                        Icons.menu_book_rounded,
                        size: 56,
                        color: coral.withValues(alpha: 0.85),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Container(
                      height: 42,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: colors.surfaceRaised,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: colors.border),
                      ),
                      child: Row(
                        children: <Widget>[
                          Icon(Icons.search_rounded, color: coral, size: 20),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              key: const ValueKey<String>('script-search'),
                              controller: _search,
                              onChanged: (String v) =>
                                  setState(() => _query = v),
                              style: TextStyle(
                                color: colors.textPrimary,
                                fontSize: 14,
                              ),
                              decoration: InputDecoration(
                                border: InputBorder.none,
                                hintText: '搜索台词',
                                hintStyle: TextStyle(
                                  color: colors.textMuted,
                                  fontSize: 14,
                                ),
                                isDense: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: () => unawaited(_openFilter()),
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        height: 42,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: coral, width: 1.2),
                        ),
                        child: Row(
                          children: <Widget>[
                            Icon(Icons.tune_rounded, color: coral, size: 18),
                            const SizedBox(width: 4),
                            Text(
                              'Filter',
                              style: TextStyle(
                                color: coral,
                                fontWeight: FontWeight.w800,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                children: <Widget>[
                  Container(
                    decoration: BoxDecoration(
                      color: colors.card,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: colors.border),
                    ),
                    padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Icon(
                              Icons.menu_book_outlined,
                              color: coral,
                              size: 22,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    _titleEn,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: colors.textPrimary,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800,
                                      height: 1.25,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    _titleZh,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: colors.textSecondary,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: coral.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: coral.withValues(alpha: 0.55),
                                ),
                              ),
                              child: Text(
                                '${lines.length} lines',
                                style: TextStyle(
                                  color: coral,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        if (lines.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 24),
                            child: Center(
                              child: Text(
                                '没有匹配的台词',
                                style: TextStyle(color: colors.textSecondary),
                              ),
                            ),
                          )
                        else
                          for (int i = 0; i < lines.length; i++) ...<Widget>[
                            if (i == 6 || i == 9)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 8,
                                ),
                                child: Divider(height: 1, color: colors.border),
                              ),
                            _CompactScriptLine(
                              colors: colors,
                              line: lines[i],
                              onDictate: () => Navigator.of(
                                context,
                              ).pop('dictation:${lines[i].index - 1}'),
                              onPractice: () => Navigator.of(
                                context,
                              ).pop('practice:${lines[i].index - 1}'),
                            ),
                          ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    decoration: BoxDecoration(
                      color: colors.card,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: colors.border),
                    ),
                    child: IntrinsicHeight(
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: _DualActionTile(
                              key: const ValueKey<String>('script-vocab-cta'),
                              icon: Icons.auto_stories_rounded,
                              iconColor: vocabGreen,
                              title: '字幕词汇',
                              titleColor: vocabGreen,
                              subtitle: 'Vocabulary',
                              onTap: _openVocab,
                              colors: colors,
                            ),
                          ),
                          VerticalDivider(
                            width: 1,
                            thickness: 1,
                            color: colors.border,
                          ),
                          Expanded(
                            child: _DualActionTile(
                              key: const ValueKey<String>('script-pdf-cta'),
                              icon: Icons.picture_as_pdf_rounded,
                              iconColor: pdfRed,
                              title: '导出 PDF',
                              titleColor: pdfRed,
                              subtitle: 'Export PDF',
                              onTap: () => unawaited(_openPdf(lines)),
                              colors: colors,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    decoration: BoxDecoration(
                      color: colors.card,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: colors.border),
                    ),
                    padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        InkWell(
                          onTap: () => Navigator.of(context).pop('dictation'),
                          borderRadius: BorderRadius.circular(8),
                          child: Row(
                            children: <Widget>[
                              Icon(Icons.edit_note_rounded, color: coral),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      '听写练习',
                                      style: TextStyle(
                                        color: colors.textPrimary,
                                        fontWeight: FontWeight.w800,
                                        fontSize: 15,
                                      ),
                                    ),
                                    Text(
                                      'Dictation Practice',
                                      style: TextStyle(
                                        color: colors.textSecondary,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Icon(
                                Icons.chevron_right_rounded,
                                color: colors.textMuted,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'Listen, type, and improve.',
                          style: TextStyle(
                            color: coral,
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '听一句，写一句，逐句对比错词。',
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 12,
                            height: 1.35,
                          ),
                        ),
                        const SizedBox(height: 12),
                        FilledButton(
                          key: const ValueKey<String>('script-dictation-start'),
                          style: FilledButton.styleFrom(
                            backgroundColor: coral,
                            foregroundColor: colors.accentOn,
                            minimumSize: const Size.fromHeight(48),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: () =>
                              Navigator.of(context).pop('dictation'),
                          child: const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: <Widget>[
                              Text(
                                '开始练习',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 16,
                                ),
                              ),
                              SizedBox(width: 6),
                              Icon(Icons.chevron_right_rounded, size: 22),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ScriptLine {
  const _ScriptLine({
    required this.index,
    required this.english,
    required this.chinese,
    this.startMs,
    this.endMs,
  });

  final int index;
  final String english;
  final String chinese;
  final int? startMs;
  final int? endMs;
}

class _CompactScriptLine extends StatelessWidget {
  const _CompactScriptLine({
    required this.colors,
    required this.line,
    required this.onDictate,
    required this.onPractice,
  });

  final StudyShellColors colors;
  final _ScriptLine line;
  final VoidCallback onDictate;
  final VoidCallback onPractice;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (line.startMs != null)
            Text(
              _ScriptBookScreenState._stamp(line),
              style: TextStyle(color: colors.textMuted, fontSize: 12),
            ),
          Text.rich(
            TextSpan(
              children: <InlineSpan>[
                TextSpan(
                  text: '${line.index}. ',
                  style: TextStyle(
                    color: colors.textMuted,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    height: 1.4,
                  ),
                ),
                TextSpan(
                  text: line.english,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    height: 1.4,
                  ),
                ),
                if (line.chinese.isNotEmpty) ...<InlineSpan>[
                  const TextSpan(text: '  '),
                  TextSpan(
                    text: line.chinese,
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 13.5,
                      height: 1.4,
                    ),
                  ),
                ],
              ],
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                _LineAction(
                  key: ValueKey<String>('line-dictate-${line.index}'),
                  colors: colors,
                  icon: Icons.mic_none_rounded,
                  label: '听写',
                  onTap: onDictate,
                ),
                _LineAction(
                  key: ValueKey<String>('line-practice-${line.index}'),
                  colors: colors,
                  icon: Icons.headphones_rounded,
                  label: '练习',
                  onTap: onPractice,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DualActionTile extends StatelessWidget {
  const _DualActionTile({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.titleColor,
    required this.subtitle,
    required this.onTap,
    required this.colors,
    super.key,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final Color titleColor;
  final String subtitle;
  final VoidCallback onTap;
  final StudyShellColors colors;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
        child: Column(
          children: <Widget>[
            Icon(icon, color: iconColor, size: 26),
            const SizedBox(height: 6),
            Text(
              title,
              style: TextStyle(
                color: titleColor,
                fontWeight: FontWeight.w800,
                fontSize: 15,
              ),
            ),
            Text(
              subtitle,
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LineAction extends StatelessWidget {
  const _LineAction({
    required this.colors,
    required this.icon,
    required this.label,
    required this.onTap,
    super.key,
  });

  final StudyShellColors colors;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      onPressed: onTap,
      style: TextButton.styleFrom(
        foregroundColor: colors.textSecondary,
        minimumSize: const Size(0, 28),
        padding: const EdgeInsets.symmetric(horizontal: 6),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
      ),
      icon: Icon(icon, size: 16),
      label: Text(label, style: const TextStyle(fontSize: 11)),
    );
  }
}

/// Returns `dictation[:idx]` / `practice[:idx]` when the user picks per-line
/// or tab actions. 字幕词汇 / 导出 PDF open in-place.
Future<String?> openScriptBookScreen(
  BuildContext context, {
  String courseTitle = 'The Crown',
  String episodeTitle = 'Episode 1',
  String courseTitleZh = '王冠',
  String episodeTitleZh = '第1集',
  String? coverPath,
  List<PlayerSubtitleLine> lines = const <PlayerSubtitleLine>[],
}) {
  return Navigator.of(context).push<String>(
    MaterialPageRoute<String>(
      builder: (_) => ScriptBookScreen(
        courseTitle: courseTitle,
        episodeTitle: episodeTitle,
        courseTitleZh: courseTitleZh,
        episodeTitleZh: episodeTitleZh,
        coverPath: coverPath,
        canEdit: true,
        lines: lines,
      ),
    ),
  );
}

/// Ensures AppDesignTokens stay in sync for light/dark when opened standalone.
ThemeData scriptBookTheme(Brightness brightness) {
  AppDesignTokens.brightness = brightness;
  return ThemeData(
    brightness: brightness,
    useMaterial3: true,
    scaffoldBackgroundColor: brightness == Brightness.dark
        ? const Color(0xFF16181E)
        : const Color(0xFFF5F6F8),
  );
}
