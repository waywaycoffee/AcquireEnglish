import 'package:flutter/material.dart';

import 'widgets/merged_learn_player_chrome.dart';
import 'widgets/study_shell_tokens.dart';

/// Full-phone preview of the merged AE coral learn/player (for confirm shots + wiring).
class MergedLearnPlayerPreview extends StatefulWidget {
  const MergedLearnPlayerPreview({super.key, this.showAppBar = true});

  final bool showAppBar;

  @override
  State<MergedLearnPlayerPreview> createState() =>
      _MergedLearnPlayerPreviewState();
}

class _MergedLearnPlayerPreviewState extends State<MergedLearnPlayerPreview> {
  bool _playing = false;
  bool _favoritesOnly = true;
  bool _autoSegment = false;
  bool _skipSilence = true;
  bool _earPolish = false;
  bool _looping = true;
  bool _ab = false;
  bool _mosaic = false;
  /// 听写练习 section visibility (user-requested clear ON/OFF 开关).
  bool _dictationPracticeOn = true;
  String _subtitleMode = '双语';
  String _speed = '1.0×';
  final TextEditingController _search = TextEditingController();

  static const List<_PreviewLine> _lines = <_PreviewLine>[
    _PreviewLine(
      english: 'You never really understand someone until you walk in their shoes.',
      chinese: '你永远无法真正理解一个人，除非你设身处地。',
      highlight: 'until you walk in their shoes.',
    ),
    _PreviewLine(
      english: 'I think the most important thing is to keep learning every day.',
      chinese: '我认为最重要的是每天坚持学习。',
    ),
    _PreviewLine(
      english: 'Practice makes progress, not perfection.',
      chinese: '练习带来进步，而非完美。',
      hidden: true,
    ),
    _PreviewLine(
      english: 'Listen carefully and repeat after me.',
      chinese: '仔细听，然后跟我读。',
      hidden: true,
    ),
  ];

  int _active = 0;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final StudyShellColors colors = StudyShellColors.of(context);
    final _PreviewLine current = _lines[_active];

    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: Column(
          children: <Widget>[
            if (widget.showAppBar)
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 12, 4),
                child: Row(
                  children: <Widget>[
                    Icon(Icons.arrow_back_rounded, color: colors.textPrimary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        children: <Widget>[
                          Text(
                            'Learn Player',
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontWeight: FontWeight.w800,
                              fontSize: 16,
                            ),
                          ),
                          Text(
                            'AE 风格 · 沉浸式学习',
                            style: TextStyle(
                              color: colors.textMuted,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.ios_share_rounded, color: colors.textSecondary),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: Stack(
                    fit: StackFit.expand,
                    children: <Widget>[
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: <Color>[
                              colors.surfaceRaised,
                              colors.accentSoft,
                              colors.background,
                            ],
                          ),
                        ),
                      ),
                      Center(
                        child: Container(
                          width: 64,
                          height: 64,
                          decoration: BoxDecoration(
                            color: colors.accent.withValues(alpha: 0.85),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            _playing
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            color: colors.accentOn,
                            size: 36,
                          ),
                        ),
                      ),
                      Positioned(
                        left: 10,
                        top: 10,
                        child: Row(
                          children: <Widget>[
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: colors.accent,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '01:23 / 05:48',
                              style: TextStyle(
                                color: colors.textPrimary,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Positioned(
                        right: 10,
                        top: 10,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: colors.surface.withValues(alpha: 0.8),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            'HD',
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        left: 10,
                        right: 10,
                        bottom: 10,
                        child: Column(
                          children: <Widget>[
                            ClipRRect(
                              borderRadius: BorderRadius.circular(2),
                              child: LinearProgressIndicator(
                                value: 83 / 348,
                                minHeight: 3,
                                backgroundColor: colors.progressTrack,
                                color: colors.accent,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Row(
                              children: <Widget>[
                                Text(
                                  '01:23',
                                  style: TextStyle(
                                    color: colors.textSecondary,
                                    fontSize: 10,
                                  ),
                                ),
                                const Spacer(),
                                Text(
                                  '-04:25',
                                  style: TextStyle(
                                    color: colors.textSecondary,
                                    fontSize: 10,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            MergedCurrentLineCard(
              english: current.english,
              chinese: current.chinese,
              indexLabel: '${_active + 1}/${_lines.length}',
              favorited: true,
              highlightTail: current.highlight,
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                children: <Widget>[
                  Container(
                    padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
                    decoration: BoxDecoration(
                      color: colors.card,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: _dictationPracticeOn
                            ? colors.accent.withValues(alpha: 0.55)
                            : colors.border,
                      ),
                    ),
                    child: Row(
                      children: <Widget>[
                        Icon(
                          Icons.edit_note_rounded,
                          color: colors.accent,
                          size: 20,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '听写',
                          style: TextStyle(
                            color: colors.accent,
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '练习',
                          style: TextStyle(
                            color: colors.accent,
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _dictationPracticeOn ? '开' : '关',
                          style: TextStyle(
                            color: _dictationPracticeOn
                                ? colors.accent
                                : colors.textMuted,
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                          ),
                        ),
                        const Spacer(),
                        if (_dictationPracticeOn) ...<Widget>[
                          Icon(
                            Icons.refresh_rounded,
                            size: 16,
                            color: colors.accent,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '重新开始',
                            style: TextStyle(
                              color: colors.accent,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        Switch.adaptive(
                          value: _dictationPracticeOn,
                          activeThumbColor: colors.accentOn,
                          activeTrackColor: colors.accent,
                          inactiveThumbColor: colors.textSecondary,
                          inactiveTrackColor: colors.surfaceRaised,
                          onChanged: (bool v) =>
                              setState(() => _dictationPracticeOn = v),
                        ),
                      ],
                    ),
                  ),
                  if (_dictationPracticeOn) ...<Widget>[
                    const SizedBox(height: 8),
                    for (int i = 0; i < _lines.length; i++) ...<Widget>[
                      Container(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(color: colors.border),
                          ),
                        ),
                        child: Row(
                          children: <Widget>[
                            SizedBox(
                              width: 22,
                              child: Text(
                                '${i + 1}',
                                style: TextStyle(
                                  color: colors.textMuted,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            Expanded(
                              child: Text(
                                _lines[i].hidden ? '…………' : _lines[i].english,
                                style: TextStyle(
                                  color: i == _active
                                      ? colors.accent
                                      : colors.textPrimary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            Icon(
                              Icons.edit_note_rounded,
                              size: 18,
                              color: colors.accent,
                            ),
                            const SizedBox(width: 8),
                            Icon(
                              Icons.menu_book_rounded,
                              size: 18,
                              color: colors.accent,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ] else
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 12, 4, 4),
                      child: Text(
                        '听写练习已关闭 · 打开开关后显示练习行',
                        style: TextStyle(
                          color: colors.textMuted,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            MergedLearnPlayerChrome(
              subtitleMode: _subtitleMode,
              speed: _speed,
              isPlaying: _playing,
              isLooping: _looping,
              abLoopActive: _ab,
              favoritesOnly: _favoritesOnly,
              autoSegmentOn: _autoSegment,
              skipSilenceOn: _skipSilence,
              earPolishOn: _earPolish,
              dictationPracticeOn: _dictationPracticeOn,
              hardsubMosaicEnabled: _mosaic,
              position: const Duration(minutes: 1, seconds: 23),
              duration: const Duration(minutes: 5, seconds: 48),
              searchController: _search,
              onToggleDictationPractice: () =>
                  setState(() => _dictationPracticeOn = !_dictationPracticeOn),
              onSelectSubtitleMode: (String m) =>
                  setState(() => _subtitleMode = m),
              onCycleSpeed: () {},
              onSpeedSelected: (String s) => setState(() => _speed = s),
              onTogglePlaying: () => setState(() => _playing = !_playing),
              onPrevLine: () => setState(
                () => _active = (_active - 1).clamp(0, _lines.length - 1),
              ),
              onNextLine: () => setState(
                () => _active = (_active + 1).clamp(0, _lines.length - 1),
              ),
              onOpenScriptBook: () {},
              onToggleFavoritesOnly: () =>
                  setState(() => _favoritesOnly = !_favoritesOnly),
              onToggleAutoSegment: () =>
                  setState(() => _autoSegment = !_autoSegment),
              onToggleSkipSilence: () =>
                  setState(() => _skipSilence = !_skipSilence),
              onToggleEarPolish: () =>
                  setState(() => _earPolish = !_earPolish),
              onOpenVip: () {},
              onRecordAssess: () {},
              onOpenSettings: () {},
              onToggleRepeat: () => setState(() => _looping = !_looping),
              onToggleAbLoop: () => setState(() => _ab = !_ab),
              onToggleHardsubMosaic: (bool v) => setState(() => _mosaic = v),
              onSeek: (_) {},
            ),
          ],
        ),
      ),
    );
  }
}

class _PreviewLine {
  const _PreviewLine({
    required this.english,
    required this.chinese,
    this.highlight,
    this.hidden = false,
  });

  final String english;
  final String chinese;
  final String? highlight;
  final bool hidden;
}
