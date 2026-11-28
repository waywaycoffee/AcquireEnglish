import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../shared/presentation/pad/app_design_tokens.dart';
import 'pdf_export_preview_screen.dart';
import 'player_mock_state.dart';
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
    this.lines = const <PlayerSubtitleLine>[],
  });

  static const String route = '/script-book';

  final String courseTitle;
  final String episodeTitle;
  final String courseTitleZh;
  final String episodeTitleZh;
  final List<PlayerSubtitleLine> lines;

  @override
  State<ScriptBookScreen> createState() => _ScriptBookScreenState();
}

class _ScriptBookScreenState extends State<ScriptBookScreen> {
  final TextEditingController _search = TextEditingController();
  String _query = '';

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

  @override
  Widget build(BuildContext context) {
    final StudyShellColors colors = StudyShellColors.of(context);
    final List<_ScriptLine> lines = _filtered;

    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 16, 8),
              child: Row(
                children: <Widget>[
                  IconButton(
                    onPressed: () => context.pop(),
                    icon: Icon(Icons.arrow_back_rounded, color: colors.accent),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          'AcquireEnglish',
                          style: TextStyle(
                            color: colors.accent,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            fontStyle: FontStyle.italic,
                          ),
                        ),
                        Text(
                          'Script Book',
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          '台词本',
                          style: TextStyle(
                            color: colors.accent,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.menu_book_outlined, color: colors.accent, size: 28),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Container(
                      height: 44,
                      decoration: BoxDecoration(
                        color: colors.surfaceRaised,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: colors.border),
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(
                        children: <Widget>[
                          Icon(Icons.search_rounded, color: colors.textMuted),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: _search,
                              onChanged: (String v) => setState(() => _query = v),
                              style: TextStyle(color: colors.textPrimary),
                              decoration: InputDecoration(
                                border: InputBorder.none,
                                hintText: 'Search scripts…',
                                hintStyle: TextStyle(color: colors.textMuted),
                                isDense: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    height: 44,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: colors.accent),
                    ),
                    child: Row(
                      children: <Widget>[
                        Icon(Icons.tune_rounded, color: colors.accent, size: 18),
                        const SizedBox(width: 4),
                        Text(
                          'Filter',
                          style: TextStyle(
                            color: colors.accent,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                children: <Widget>[
                  Container(
                    decoration: BoxDecoration(
                      color: colors.card,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: colors.border),
                    ),
                    padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Icon(Icons.menu_book_rounded, color: colors.accent),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    '${widget.courseTitle} – ${widget.episodeTitle}',
                                    style: TextStyle(
                                      color: colors.textPrimary,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 15,
                                    ),
                                  ),
                                  Text(
                                    '${widget.courseTitleZh} – ${widget.episodeTitleZh}',
                                    style: TextStyle(
                                      color: colors.textSecondary,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: colors.surfaceRaised,
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Row(
                                children: <Widget>[
                                  Container(
                                    width: 6,
                                    height: 6,
                                    decoration: BoxDecoration(
                                      color: colors.accent,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    '${lines.length} lines',
                                    style: TextStyle(
                                      color: colors.textSecondary,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        for (final _ScriptLine line in lines) ...<Widget>[
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                SizedBox(
                                  width: 28,
                                  child: Text(
                                    '${line.index}.',
                                    style: TextStyle(
                                      color: colors.textMuted,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: <Widget>[
                                      Text(
                                        line.english,
                                        style: TextStyle(
                                          color: colors.textPrimary,
                                          fontStyle: FontStyle.italic,
                                          fontWeight: FontWeight.w600,
                                          height: 1.35,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        line.chinese,
                                        style: TextStyle(
                                          color: colors.textSecondary,
                                          height: 1.3,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Divider(height: 1, color: colors.border),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: _ActionTile(
                          colors: colors,
                          icon: Icons.translate_rounded,
                          label: '字幕词汇 / Vocabulary',
                          onTap: () {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('字幕词汇：词频 + 考级过滤')),
                            );
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _ActionTile(
                          colors: colors,
                          icon: Icons.picture_as_pdf_outlined,
                          label: '导出PDF / Export PDF',
                          onTap: () {
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => PdfExportPreviewScreen(
                                  title:
                                      '${widget.courseTitleZh} · ${widget.episodeTitleZh}',
                                  lines: lines
                                      .map(
                                        (_ScriptLine l) => PdfExportLine(
                                          english: l.english,
                                          chinese: l.chinese,
                                        ),
                                      )
                                      .toList(growable: false),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Container(
                    decoration: BoxDecoration(
                      color: colors.card,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: colors.border),
                    ),
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Icon(Icons.edit_note_rounded, color: colors.accent),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '听写练习 / Dictation Practice',
                                style: TextStyle(
                                  color: colors.textPrimary,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            Icon(
                              Icons.chevron_right_rounded,
                              color: colors.textMuted,
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Listen, type, and improve.',
                          style: TextStyle(
                            color: colors.accent,
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                        Text(
                          'Listen to the line and type what you hear.',
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(height: 12),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: colors.accent,
                            foregroundColor: colors.accentOn,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: () {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('进入听写练习')),
                            );
                          },
                          child: const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: <Widget>[
                              Text(
                                '开始练习 / Start Practicing',
                                style: TextStyle(fontWeight: FontWeight.w800),
                              ),
                              SizedBox(width: 6),
                              Icon(Icons.arrow_forward_rounded, size: 18),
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
  });

  final int index;
  final String english;
  final String chinese;
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.colors,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final StudyShellColors colors;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: colors.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: colors.border),
          ),
          child: Row(
            children: <Widget>[
              Icon(icon, color: colors.accent, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    color: colors.accent,
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> openScriptBookScreen(
  BuildContext context, {
  String courseTitle = 'The Crown',
  String episodeTitle = 'Episode 1',
  String courseTitleZh = '王冠',
  String episodeTitleZh = '第1集',
  List<PlayerSubtitleLine> lines = const <PlayerSubtitleLine>[],
}) {
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => ScriptBookScreen(
        courseTitle: courseTitle,
        episodeTitle: episodeTitle,
        courseTitleZh: courseTitleZh,
        episodeTitleZh: episodeTitleZh,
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
