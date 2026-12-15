import 'package:flutter/material.dart';

import '../../../shared/presentation/pad/app_design_tokens.dart';
import '../player_mock_state.dart';
import '../../../shared/presentation/pad/pad_top_bar.dart';

/// What the proofreading pass produced.
class SubtitleProofreadResult {
  const SubtitleProofreadResult({
    required this.lines,
    required this.notes,
    this.openWordCards = false,
  });

  final List<PlayerSubtitleLine> lines;
  final Map<int, String> notes;
  final bool openWordCards;
}

/// 字幕校对向导：逐行走一遍，边听边改，顺手留笔记。
///
/// Built on what the app already has — subtitle cues from ASR/official tracks,
/// per-line playback, line notes and the episode word deck. No OCR involved.
class SubtitleProofreadScreen extends StatefulWidget {
  const SubtitleProofreadScreen({
    required this.lines,
    required this.initialNotes,
    required this.onPlayLine,
    required this.onStopPlayback,
    this.onCollectWord,
    super.key,
  });

  final List<PlayerSubtitleLine> lines;
  final Map<int, String> initialNotes;
  final Future<void> Function(PlayerSubtitleLine line) onPlayLine;
  final VoidCallback onStopPlayback;

  /// Collects one word from the current line into the word book.
  final ValueChanged<String>? onCollectWord;

  @override
  State<SubtitleProofreadScreen> createState() =>
      _SubtitleProofreadScreenState();
}

class _SubtitleProofreadScreenState extends State<SubtitleProofreadScreen> {
  late final List<TextEditingController> _english;
  late final List<TextEditingController> _chinese;
  late final Map<int, String> _notes;
  late final Set<int> _checked;

  /// Words already sent to the word book during this pass.
  final Set<String> _collected = <String>{};
  int _index = 0;
  bool _playing = false;
  bool _openWordCards = false;

  @override
  void initState() {
    super.initState();
    _english = <TextEditingController>[
      for (final PlayerSubtitleLine line in widget.lines)
        TextEditingController(text: line.english),
    ];
    _chinese = <TextEditingController>[
      for (final PlayerSubtitleLine line in widget.lines)
        TextEditingController(text: line.chinese),
    ];
    _notes = Map<int, String>.of(widget.initialNotes);
  }

  @override
  void dispose() {
    for (final TextEditingController controller in _english) {
      controller.dispose();
    }
    for (final TextEditingController controller in _chinese) {
      controller.dispose();
    }
    super.dispose();
  }

  PlayerSubtitleLine get _current => widget.lines[_index];

  @override
  Widget build(BuildContext context) {
    if (widget.lines.isEmpty) {
      return Scaffold(
        backgroundColor: AppDesignTokens.softWhite,
        appBar: AppBar(
          leading: secondaryBackLeading(context),backgroundColor: Colors.transparent, elevation: 0),
        body: Center(
          child: Text(
            '这一集还没有可校对的字幕',
            style: TextStyle(color: AppDesignTokens.textSecondary),
          ),
        ),
      );
    }
    final String note = _notes[_current.startMs] ?? '';
    return Scaffold(
      backgroundColor: AppDesignTokens.softWhite,
      appBar: AppBar(
        leading: secondaryBackLeading(context),
        backgroundColor: Colors.transparent,
        elevation: 0,
        foregroundColor: AppDesignTokens.textPrimary,
        title: Text('逐行校对 ${_index + 1}/${widget.lines.length}'),
        actions: <Widget>[
          TextButton(
            onPressed: _finish,
            child: Text(
              '完成',
              style: TextStyle(
                color: AppDesignTokens.brandGreenDark,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
              children: <Widget>[
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: _checked.length / widget.lines.length,
                    minHeight: 5,
                    backgroundColor: const Color(0xFFE1E7E1),
                    color: AppDesignTokens.brandGreen,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '已核对 ${_checked.length} 行 · ${_current.startTime}',
                  style: TextStyle(
                    color: AppDesignTokens.textSecondary,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                  decoration: BoxDecoration(
                    color: AppDesignTokens.appWhite,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppDesignTokens.borderGray),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      TextField(
                        controller: _english[_index],
                        minLines: 2,
                        maxLines: 5,
                        style: TextStyle(
                          color: AppDesignTokens.textPrimary,
                          fontSize: 16,
                          height: 1.4,
                        ),
                        decoration: const InputDecoration(
                          labelText: '英文字幕',
                          border: InputBorder.none,
                        ),
                        onChanged: (_) => setState(() {
                          _checked.add(_index);
                        }),
                      ),
                      TextField(
                        controller: _chinese[_index],
                        minLines: 1,
                        maxLines: 3,
                        style: TextStyle(
                          color: AppDesignTokens.textSecondary,
                          fontSize: 13.5,
                          height: 1.4,
                        ),
                        decoration: const InputDecoration(
                          labelText: '中文字幕（可改）',
                          border: InputBorder.none,
                          isDense: true,
                        ),
                        onChanged: (_) => setState(() {
                          _checked.add(_index);
                        }),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _togglePlay,
                        icon: Icon(
                          _playing
                              ? Icons.stop_rounded
                              : Icons.play_arrow_rounded,
                        ),
                        label: Text(_playing ? '停止' : '听这一句'),
                      ),
                    ),
                  ],
                ),
                if (widget.onCollectWord != null) ...<Widget>[
                  const SizedBox(height: 10),
                  Text(
                    '点一个词收进生词本',
                    style: TextStyle(
                      color: AppDesignTokens.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: <Widget>[
                      for (final String word in _lineWords(_current))
                        ActionChip(
                          label: Text(
                            _collected.contains(word) ? '$word ✓' : word,
                            style: const TextStyle(fontSize: 12.5),
                          ),
                          backgroundColor: _collected.contains(word)
                              ? AppDesignTokens.brandGreen.withValues(alpha: 0.16)
                              : AppDesignTokens.appWhite,
                          onPressed: () {
                            if (_collected.contains(word)) return;
                            widget.onCollectWord!(word);
                            setState(() => _collected.add(word));
                          },
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 16),
                TextFormField(
                  key: ValueKey<int>(_current.startMs),
                  initialValue: note,
                  minLines: 1,
                  maxLines: 4,
                  style: const TextStyle(fontSize: 14, height: 1.4),
                  decoration: const InputDecoration(
                    labelText: '这一行想记什么（可选）',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (String value) {
                    if (value.trim().isEmpty) {
                      _notes.remove(_current.startMs);
                    } else {
                      _notes[_current.startMs] = value.trim();
                    }
                  },
                ),
                const SizedBox(height: 18),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _index == 0 ? null : () => _go(-1),
                        child: const Text('上一行'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: AppDesignTokens.brandGreen,
                          foregroundColor: AppDesignTokens.onAccent,
                          minimumSize: const Size.fromHeight(46),
                        ),
                        onPressed: () {
                          setState(() => _checked.add(_index));
                          if (_index + 1 >= widget.lines.length) {
                            _finish();
                            return;
                          }
                          _go(1);
                        },
                        child: Text(
                          _index + 1 >= widget.lines.length ? '校对完，保存' : '这行没问题，下一行',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                TextButton.icon(
                  onPressed: () {
                    _openWordCards = true;
                    _finish();
                  },
                  icon: Icon(
                    Icons.style_rounded,
                    size: 18,
                    color: AppDesignTokens.textSecondary,
                  ),
                  label: Text(
                    '看完去收本集单词卡',
                    style: TextStyle(color: AppDesignTokens.textSecondary),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _go(int delta) {
    _stopPlayback();
    setState(() => _index = (_index + delta).clamp(0, widget.lines.length - 1));
  }

  void _stopPlayback() {
    if (_playing) {
      widget.onStopPlayback();
      _playing = false;
    }
  }

  void _togglePlay() {
    if (_playing) {
      setState(() {
        _playing = false;
      });
      widget.onStopPlayback();
      return;
    }
    setState(() => _playing = true);
    widget.onPlayLine(_current);
  }

  /// Words offered for one-tap collection: 3+ letters, once each.
  List<String> _lineWords(PlayerSubtitleLine line) {
    final Set<String> seen = <String>{};
    for (final RegExpMatch match
        in RegExp("[A-Za-z][A-Za-z'-]{2,}").allMatches(line.english)) {
      seen.add(match.group(0)!);
    }
    return seen.take(12).toList(growable: false);
  }

  void _finish() {
    _stopPlayback();
    final List<PlayerSubtitleLine> edited = <PlayerSubtitleLine>[];
    for (int i = 0; i < widget.lines.length; i++) {
      final String text = _english[i].text.trim();
      final String zh = _chinese[i].text.trim();
      final PlayerSubtitleLine line = widget.lines[i];
      edited.add(
        line.copyWith(
          english: text.isEmpty ? null : text,
          chinese: zh.isEmpty ? null : zh,
        ),
      );
    }
    Navigator.of(context).pop(
      SubtitleProofreadResult(
        lines: edited,
        notes: Map<int, String>.of(_notes),
        openWordCards: _openWordCards,
      ),
    );
  }
}