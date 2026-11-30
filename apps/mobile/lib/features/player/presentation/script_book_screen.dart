import 'dart:async';
import 'dart:ui' show FontFeature;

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

/// 台词本 — AE charcoal+coral (approved: ref-script-book-approved.png).
/// No bottom tab bar; pushed over the player / shell.
class ScriptBookScreen extends StatefulWidget {
  const ScriptBookScreen({
    super.key,
    this.courseTitle = 'The Crown',
    this.episodeTitle = 'Episode 1',
    this.courseTitleZh = '王冠',
    this.episodeTitleZh = '第1集',
    this.coverPath,
    this.lines = const <PlayerSubtitleLine>[],
  });

  static const String route = '/script-book';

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
  int _tab = 0; // 0 台词 · 1 听写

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
        english: 'You never really understand someone until you walk in their shoes.',
        chinese: '你永远无法真正理解一个人，除非你设身处地。',
      ),
      _ScriptLine(
        index: 4,
        english: 'I think the most important thing is to keep learning every day.',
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

  String _stamp(_ScriptLine line) {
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

  void _openVocab() {
    unawaited(
      openSubtitleVocabFreqScreen(
        context,
        title: '${widget.courseTitleZh} · ${widget.episodeTitleZh}',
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

  @override
  Widget build(BuildContext context) {
    final StudyShellColors colors = StudyShellColors.of(context);
    final List<_ScriptLine> lines = _filtered;
    const Color vocabGreen = Color(0xFF2E9B4F);
    const Color pdfRed = Color(0xFFD94B45);

    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 16, 0),
              child: Row(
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
                    child: Container(
                      height: 40,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(
                        color: colors.surfaceRaised,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: <Widget>[
                          Icon(
                            Icons.search_rounded,
                            color: colors.textMuted,
                            size: 20,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: TextField(
                              key: const ValueKey<String>('script-search'),
                              controller: _search,
                              onChanged: (String v) =>
                                  setState(() => _query = v),
                              style: TextStyle(color: colors.textPrimary),
                              decoration: InputDecoration(
                                border: InputBorder.none,
                                hintText: '搜索台词',
                                hintStyle: TextStyle(color: colors.textMuted),
                                isDense: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    '台词本',
                    style: TextStyle(
                      color: colors.accent,
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
              child: Text(
                '${widget.courseTitleZh} · ${widget.episodeTitleZh} · ${lines.length} 句',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Row(
              children: <Widget>[
                for (final (int i, IconData icon, String label) in <(int, IconData, String)>[
                  (0, Icons.format_list_bulleted_rounded, '台词'),
                  (1, Icons.edit_note_rounded, '听写'),
                ])
                  Expanded(
                    child: InkWell(
                      key: ValueKey<String>('script-tab-$i'),
                      onTap: () => setState(() => _tab = i),
                      child: Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Column(
                          children: <Widget>[
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: <Widget>[
                                Icon(
                                  icon,
                                  size: 20,
                                  color: _tab == i
                                      ? colors.textPrimary
                                      : colors.textMuted,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  label,
                                  style: TextStyle(
                                    color: _tab == i
                                        ? colors.textPrimary
                                        : colors.textMuted,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 13,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Container(
                              height: 2,
                              color: _tab == i
                                  ? colors.accent
                                  : Colors.transparent,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            Divider(height: 1, color: colors.border),
            Expanded(
              child: _tab == 1
                  ? _DictationPane(
                      colors: colors,
                      onStart: () => Navigator.of(context).pop('dictation'),
                    )
                  : lines.isEmpty
                  ? Center(
                      child: Text(
                        '没有匹配的台词',
                        style: TextStyle(color: colors.textSecondary),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.only(bottom: 8),
                      itemCount: lines.length,
                      separatorBuilder: (_, __) =>
                          Divider(height: 1, color: colors.border),
                      itemBuilder: (BuildContext context, int i) {
                        final _ScriptLine line = lines[i];
                        return Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Row(
                                children: <Widget>[
                                  Text(
                                    '${line.index}',
                                    style: TextStyle(
                                      color: colors.textMuted,
                                      fontStyle: FontStyle.italic,
                                      fontSize: 12,
                                    ),
                                  ),
                                  const Spacer(),
                                  Padding(
                                    padding: const EdgeInsets.only(right: 8),
                                    child: Text(
                                      _stamp(line),
                                      style: TextStyle(
                                        color: colors.textMuted,
                                        fontSize: 11,
                                        fontFeatures: const <FontFeature>[
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: Text(
                                  line.english,
                                  style: TextStyle(
                                    color: colors.textPrimary,
                                    fontWeight: FontWeight.w600,
                                    height: 1.35,
                                  ),
                                ),
                              ),
                              if (line.chinese.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(
                                    top: 2,
                                    right: 8,
                                  ),
                                  child: Text(
                                    line.chinese,
                                    style: TextStyle(
                                      color: colors.textSecondary,
                                      height: 1.3,
                                    ),
                                  ),
                                ),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: <Widget>[
                                  _LineAction(
                                    key: ValueKey<String>(
                                      'line-dictate-${line.index}',
                                    ),
                                    colors: colors,
                                    icon: Icons.mic_none_rounded,
                                    label: '听写',
                                    onTap: () => Navigator.of(context)
                                        .pop('dictation:${line.index - 1}'),
                                  ),
                                  _LineAction(
                                    key: ValueKey<String>(
                                      'line-practice-${line.index}',
                                    ),
                                    colors: colors,
                                    icon: Icons.headphones_rounded,
                                    label: '练习',
                                    onTap: () => Navigator.of(context)
                                        .pop('practice:${line.index - 1}'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: FilledButton(
                      key: const ValueKey<String>('script-vocab-cta'),
                      style: FilledButton.styleFrom(
                        backgroundColor: vocabGreen,
                        foregroundColor: Colors.white,
                        minimumSize: const Size.fromHeight(48),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                      onPressed: _openVocab,
                      child: const Text(
                        '字幕词汇',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      key: const ValueKey<String>('script-pdf-cta'),
                      style: FilledButton.styleFrom(
                        backgroundColor: pdfRed,
                        foregroundColor: Colors.white,
                        minimumSize: const Size.fromHeight(48),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                      onPressed: () => unawaited(_openPdf(lines)),
                      child: const Text(
                        '导出 PDF',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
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
        minimumSize: const Size(0, 32),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      icon: Icon(icon, size: 18),
      label: Text(label, style: const TextStyle(fontSize: 12)),
    );
  }
}

class _DictationPane extends StatelessWidget {
  const _DictationPane({required this.colors, required this.onStart});

  final StudyShellColors colors;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: <Widget>[
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: colors.card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: colors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Icon(Icons.edit_note_rounded, color: colors.accent),
                  const SizedBox(width: 8),
                  Text(
                    '听写练习',
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '听一句，写一句，逐句对比错词。',
                style: TextStyle(color: colors.textSecondary, fontSize: 12),
              ),
              const SizedBox(height: 12),
              FilledButton(
                key: const ValueKey<String>('script-dictation-start'),
                style: FilledButton.styleFrom(
                  backgroundColor: colors.accent,
                  foregroundColor: colors.accentOn,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: onStart,
                child: const Text(
                  '开始听写',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
        ),
      ],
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
