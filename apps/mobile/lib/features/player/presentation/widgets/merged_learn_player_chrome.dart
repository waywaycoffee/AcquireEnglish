import 'package:flutter/material.dart';

import '../../../shared/presentation/android_system_inset.dart';
import '../subtitle_display_mode.dart';
import 'player_video_panel.dart';
import 'study_shell_tokens.dart';

/// Dense AE coral learn-player chrome: merges coral immersive + feature-dense tools.
///
/// Tool inventory (both approved refs):
/// 台词本 / 收藏 / 自动分段 / 跳过空白 / 磨耳朵 / VIP ·
/// 录评 / 上一句 / 播放 / 下一句 / 设置 · 复读 / AB / 字幕 / 遮 / 倍速.
/// Sentence search lives in the player top bar as a search icon (not a chrome row).
class MergedLearnPlayerChrome extends StatelessWidget {
  const MergedLearnPlayerChrome({
    required this.subtitleMode,
    required this.speed,
    required this.isPlaying,
    required this.isLooping,
    required this.abLoopActive,
    required this.favoritesOnly,
    required this.autoSegmentOn,
    required this.skipSilenceOn,
    required this.earPolishOn,
    required this.hardsubMosaicEnabled,
    required this.position,
    required this.duration,
    required this.onSelectSubtitleMode,
    required this.onCycleSpeed,
    required this.onTogglePlaying,
    required this.onPrevLine,
    required this.onNextLine,
    required this.onOpenScriptBook,
    required this.onToggleFavoritesOnly,
    required this.onToggleAutoSegment,
    required this.onToggleSkipSilence,
    required this.onToggleEarPolish,
    required this.onOpenVip,
    required this.onRecordAssess,
    required this.onOpenSettings,
    required this.onToggleRepeat,
    required this.onToggleAbLoop,
    required this.onToggleHardsubMosaic,
    this.dictationPracticeOn = false,
    this.onToggleDictationPractice,
    this.onOpenShangMethod,
    this.onSeek,
    this.onSpeedSelected,
    this.searchController,
    this.onSearchChanged,
    this.onOpenSubtitleSearch,
    this.showSearch = false,
    this.isVip = false,
    super.key,
  });

  final String subtitleMode;
  final String speed;
  final bool isPlaying;
  final bool isLooping;
  final bool abLoopActive;
  final bool favoritesOnly;
  final bool autoSegmentOn;
  final bool skipSilenceOn;
  final bool earPolishOn;
  final bool hardsubMosaicEnabled;
  /// Toolbar 听写练习开关 — when off, parent collapses dictation UI.
  final bool dictationPracticeOn;
  final VoidCallback? onToggleDictationPractice;
  final VoidCallback? onOpenShangMethod;
  final Duration position;
  final Duration duration;
  final ValueChanged<String> onSelectSubtitleMode;
  final VoidCallback onCycleSpeed;
  final VoidCallback onTogglePlaying;
  final VoidCallback onPrevLine;
  final VoidCallback onNextLine;
  final VoidCallback onOpenScriptBook;
  final VoidCallback onToggleFavoritesOnly;
  final VoidCallback onToggleAutoSegment;
  final VoidCallback onToggleSkipSilence;
  final VoidCallback onToggleEarPolish;
  final VoidCallback onOpenVip;
  final VoidCallback onRecordAssess;
  final VoidCallback onOpenSettings;
  final VoidCallback onToggleRepeat;
  final VoidCallback onToggleAbLoop;
  final ValueChanged<bool> onToggleHardsubMosaic;
  final ValueChanged<double>? onSeek;
  final ValueChanged<String>? onSpeedSelected;
  final TextEditingController? searchController;
  final ValueChanged<String>? onSearchChanged;
  final VoidCallback? onOpenSubtitleSearch;
  final bool showSearch;
  final bool isVip;

  static String formatClock(Duration value) {
    final int totalSeconds = value.inSeconds.clamp(0, 24 * 3600);
    final int minutes = totalSeconds ~/ 60;
    final int seconds = totalSeconds % 60;
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  String get _speedLabel {
    if (speed == '1.0×' || speed == '1×') return '1.0x';
    return speed.replaceAll('×', 'x');
  }

  @override
  Widget build(BuildContext context) {
    final StudyShellColors colors = StudyShellColors.of(context);
    final double bottomInset = systemBottomInsetOf(context);
    final double progress = duration.inMilliseconds <= 0
        ? 0
        : (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);
    final String modeLabel = SubtitleDisplayMode.label(subtitleMode);

    return Material(
      color: colors.background,
      child: Padding(
        padding: EdgeInsets.fromLTRB(10, 4, 10, 6 + bottomInset),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (showSearch) ...<Widget>[
              _SearchRow(
                colors: colors,
                controller: searchController,
                onChanged: onSearchChanged,
                onOpen: onOpenSubtitleSearch,
              ),
              const SizedBox(height: 8),
            ],
            _ToolChipRow(
              colors: colors,
              favoritesOnly: favoritesOnly,
              autoSegmentOn: autoSegmentOn,
              skipSilenceOn: skipSilenceOn,
              earPolishOn: earPolishOn,
              dictationPracticeOn: dictationPracticeOn,
              isVip: isVip,
              onOpenScriptBook: onOpenScriptBook,
              onToggleFavoritesOnly: onToggleFavoritesOnly,
              onToggleAutoSegment: onToggleAutoSegment,
              onToggleSkipSilence: onToggleSkipSilence,
              onToggleEarPolish: onToggleEarPolish,
              onToggleDictationPractice: onToggleDictationPractice,
              onOpenShangMethod: onOpenShangMethod,
              onOpenVip: onOpenVip,
            ),
            const SizedBox(height: 8),
            _ProgressRow(
              colors: colors,
              progress: progress,
              position: position,
              duration: duration,
              onSeek: onSeek,
            ),
            const SizedBox(height: 8),
            _TransportRow(
              colors: colors,
              isPlaying: isPlaying,
              onRecordAssess: onRecordAssess,
              onPrevLine: onPrevLine,
              onTogglePlaying: onTogglePlaying,
              onNextLine: onNextLine,
              onOpenSettings: onOpenSettings,
            ),
            const SizedBox(height: 8),
            _LearningToolsRow(
              colors: colors,
              isLooping: isLooping,
              abLoopActive: abLoopActive,
              modeLabel: modeLabel,
              hardsubMosaicEnabled: hardsubMosaicEnabled,
              speedLabel: _speedLabel,
              onToggleRepeat: onToggleRepeat,
              onToggleAbLoop: onToggleAbLoop,
              onSelectSubtitleMode: onSelectSubtitleMode,
              onToggleHardsubMosaic: onToggleHardsubMosaic,
              onCycleSpeed: onCycleSpeed,
              onSpeedSelected: onSpeedSelected,
            ),
          ],
        ),
      ),
    );
  }
}

class _SearchRow extends StatelessWidget {
  const _SearchRow({
    required this.colors,
    this.controller,
    this.onChanged,
    this.onOpen,
  });

  final StudyShellColors colors;
  final TextEditingController? controller;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 40,
      decoration: BoxDecoration(
        color: colors.surfaceRaised,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.border),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: <Widget>[
          Icon(Icons.search_rounded, size: 18, color: colors.textMuted),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: controller,
              onChanged: onChanged,
              readOnly: onOpen != null,
              onTap: onOpen,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                hintText: '搜索句子或关键词…',
                hintStyle: TextStyle(
                  color: colors.textMuted,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
          if (onOpen != null) Icon(Icons.chevron_right, size: 18, color: colors.accent),
        ],
      ),
    );
  }
}

class _ToolChipRow extends StatelessWidget {
  const _ToolChipRow({
    required this.colors,
    required this.favoritesOnly,
    required this.autoSegmentOn,
    required this.skipSilenceOn,
    required this.earPolishOn,
    required this.dictationPracticeOn,
    required this.isVip,
    required this.onOpenScriptBook,
    required this.onToggleFavoritesOnly,
    required this.onToggleAutoSegment,
    required this.onToggleSkipSilence,
    required this.onToggleEarPolish,
    required this.onOpenVip,
    this.onToggleDictationPractice,
    this.onOpenShangMethod,
  });

  final StudyShellColors colors;
  final bool favoritesOnly;
  final bool autoSegmentOn;
  final bool skipSilenceOn;
  final bool earPolishOn;
  final bool dictationPracticeOn;
  final bool isVip;
  final VoidCallback onOpenScriptBook;
  final VoidCallback onToggleFavoritesOnly;
  final VoidCallback onToggleAutoSegment;
  final VoidCallback onToggleSkipSilence;
  final VoidCallback onToggleEarPolish;
  final VoidCallback onOpenVip;
  final VoidCallback? onToggleDictationPractice;
  final VoidCallback? onOpenShangMethod;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: <Widget>[
          _Chip(
            colors: colors,
            icon: Icons.menu_book_outlined,
            label: '更多 › 台词本',
            onTap: onOpenScriptBook,
          ),
          _Chip(
            colors: colors,
            icon: favoritesOnly ? Icons.star_rounded : Icons.star_outline_rounded,
            label: favoritesOnly ? '已收藏' : '收藏',
            active: favoritesOnly,
            onTap: onToggleFavoritesOnly,
          ),
          if (onToggleDictationPractice != null)
            _Chip(
              colors: colors,
              icon: Icons.edit_note_rounded,
              label: dictationPracticeOn ? '听写·开' : '听写·关',
              active: dictationPracticeOn,
              onTap: onToggleDictationPractice!,
            ),
          _Chip(
            colors: colors,
            icon: Icons.auto_awesome_motion_rounded,
            label: '自动分段',
            active: autoSegmentOn,
            onTap: onToggleAutoSegment,
          ),
          _Chip(
            colors: colors,
            icon: Icons.fast_forward_rounded,
            label: '跳过空白',
            active: skipSilenceOn,
            onTap: onToggleSkipSilence,
          ),
          if (onOpenShangMethod != null)
            _Chip(
              colors: colors,
              icon: Icons.school_outlined,
              label: '尚雯婕',
              onTap: onOpenShangMethod!,
            ),
          _Chip(
            colors: colors,
            icon: Icons.hearing_rounded,
            label: '磨耳朵',
            active: earPolishOn,
            onTap: onToggleEarPolish,
          ),
          _Chip(
            colors: colors,
            icon: Icons.workspace_premium_rounded,
            label: isVip ? 'VIP' : 'VIP',
            active: isVip,
            onTap: onOpenVip,
          ),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.colors,
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
  });

  final StudyShellColors colors;
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Material(
        color: active ? colors.accentSoft : colors.surface,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(20),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: active ? colors.accent : colors.border,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(
                  icon,
                  size: 15,
                  color: active ? colors.accent : colors.textSecondary,
                ),
                const SizedBox(width: 4),
                Text(
                  label,
                  style: TextStyle(
                    color: active ? colors.accent : colors.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ProgressRow extends StatelessWidget {
  const _ProgressRow({
    required this.colors,
    required this.progress,
    required this.position,
    required this.duration,
    this.onSeek,
  });

  final StudyShellColors colors;
  final double progress;
  final Duration position;
  final Duration duration;
  final ValueChanged<double>? onSeek;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Text(
          MergedLearnPlayerChrome.formatClock(position),
          style: TextStyle(
            color: colors.textMuted,
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
        ),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
              activeTrackColor: colors.accent,
              inactiveTrackColor: colors.progressTrack,
              thumbColor: colors.accent,
            ),
            child: Slider(
              value: progress,
              onChanged: onSeek,
            ),
          ),
        ),
        Text(
          MergedLearnPlayerChrome.formatClock(duration),
          style: TextStyle(
            color: colors.textMuted,
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

class _TransportRow extends StatelessWidget {
  const _TransportRow({
    required this.colors,
    required this.isPlaying,
    required this.onRecordAssess,
    required this.onPrevLine,
    required this.onTogglePlaying,
    required this.onNextLine,
    required this.onOpenSettings,
  });

  final StudyShellColors colors;
  final bool isPlaying;
  final VoidCallback onRecordAssess;
  final VoidCallback onPrevLine;
  final VoidCallback onTogglePlaying;
  final VoidCallback onNextLine;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: <Widget>[
        _TransportIcon(
          colors: colors,
          icon: Icons.mic_rounded,
          label: '录评',
          accent: true,
          onTap: onRecordAssess,
        ),
        _TransportIcon(
          colors: colors,
          icon: Icons.skip_previous_rounded,
          label: '上一句',
          onTap: onPrevLine,
        ),
        Material(
          color: colors.accent,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            onTap: onTogglePlaying,
            borderRadius: BorderRadius.circular(16),
            child: SizedBox(
              width: 56,
              height: 48,
              child: Icon(
                isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                color: colors.accentOn,
                size: 30,
              ),
            ),
          ),
        ),
        _TransportIcon(
          colors: colors,
          icon: Icons.skip_next_rounded,
          label: '下一句',
          onTap: onNextLine,
        ),
        _TransportIcon(
          colors: colors,
          icon: Icons.settings_rounded,
          label: '设置',
          onTap: onOpenSettings,
        ),
      ],
    );
  }
}

class _TransportIcon extends StatelessWidget {
  const _TransportIcon({
    required this.colors,
    required this.icon,
    required this.label,
    required this.onTap,
    this.accent = false,
  });

  final StudyShellColors colors;
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final Color color = accent ? colors.accent : colors.textSecondary;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, color: color, size: 22),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 10,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LearningToolsRow extends StatelessWidget {
  const _LearningToolsRow({
    required this.colors,
    required this.isLooping,
    required this.abLoopActive,
    required this.modeLabel,
    required this.hardsubMosaicEnabled,
    required this.speedLabel,
    required this.onToggleRepeat,
    required this.onToggleAbLoop,
    required this.onSelectSubtitleMode,
    required this.onToggleHardsubMosaic,
    required this.onCycleSpeed,
    this.onSpeedSelected,
  });

  final StudyShellColors colors;
  final bool isLooping;
  final bool abLoopActive;
  final String modeLabel;
  final bool hardsubMosaicEnabled;
  final String speedLabel;
  final VoidCallback onToggleRepeat;
  final VoidCallback onToggleAbLoop;
  final ValueChanged<String> onSelectSubtitleMode;
  final ValueChanged<bool> onToggleHardsubMosaic;
  final VoidCallback onCycleSpeed;
  final ValueChanged<String>? onSpeedSelected;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Expanded(
          child: _ToolTile(
            colors: colors,
            icon: Icons.replay_rounded,
            label: '复读',
            active: isLooping,
            onTap: onToggleRepeat,
          ),
        ),
        Expanded(
          child: _ToolTile(
            colors: colors,
            icon: Icons.repeat_one_rounded,
            label: 'AB',
            active: abLoopActive,
            onTap: onToggleAbLoop,
          ),
        ),
        Expanded(
          child: PopupMenuButton<String>(
            tooltip: '字幕',
            color: colors.card,
            onSelected: onSelectSubtitleMode,
            itemBuilder: (BuildContext context) {
              return SubtitleDisplayMode.learningModes
                  .map(
                    (String mode) => CheckedPopupMenuItem<String>(
                      value: mode,
                      checked: mode == modeLabel,
                      child: Text(mode),
                    ),
                  )
                  .toList(growable: false);
            },
            child: _ToolTile(
              colors: colors,
              icon: Icons.closed_caption_rounded,
              label: '字幕',
              active: false,
              onTap: null,
            ),
          ),
        ),
        Expanded(
          child: _ToolTile(
            colors: colors,
            icon: hardsubMosaicEnabled
                ? Icons.visibility_off_rounded
                : Icons.visibility_rounded,
            label: '遮',
            active: hardsubMosaicEnabled,
            onTap: () => onToggleHardsubMosaic(!hardsubMosaicEnabled),
          ),
        ),
        Expanded(
          child: PopupMenuButton<String>(
            tooltip: '倍速',
            color: colors.card,
            onSelected: onSpeedSelected ?? (_) => onCycleSpeed(),
            itemBuilder: (BuildContext context) {
              return PlayerVideoPanel.kSpeedOptions
                  .map(
                    (String option) => PopupMenuItem<String>(
                      value: option,
                      child: Text(option),
                    ),
                  )
                  .toList(growable: false);
            },
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 3),
              padding: const EdgeInsets.symmetric(vertical: 8),
              decoration: BoxDecoration(
                color: colors.accentSoft,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: colors.accent),
              ),
              child: Center(
                child: Text(
                  speedLabel,
                  style: TextStyle(
                    color: colors.accent,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ToolTile extends StatelessWidget {
  const _ToolTile({
    required this.colors,
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final StudyShellColors colors;
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final Color color = active ? colors.accent : colors.textSecondary;
    final Widget body = Container(
      margin: const EdgeInsets.symmetric(horizontal: 3),
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        color: active ? colors.accentSoft : colors.surfaceRaised,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: active ? colors.accent : colors.border),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 18, color: color),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 10,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return body;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: body,
    );
  }
}

/// Current-line highlight + optional dictation stub used above the chrome.
class MergedCurrentLineCard extends StatelessWidget {
  const MergedCurrentLineCard({
    required this.english,
    required this.chinese,
    required this.indexLabel,
    this.favorited = false,
    this.onToggleFavorite,
    this.highlightTail,
    super.key,
  });

  final String english;
  final String chinese;
  final String indexLabel;
  final bool favorited;
  final VoidCallback? onToggleFavorite;
  final String? highlightTail;

  @override
  Widget build(BuildContext context) {
    final StudyShellColors colors = StudyShellColors.of(context);
    final String head = highlightTail != null && english.endsWith(highlightTail!)
        ? english.substring(0, english.length - highlightTail!.length)
        : english;
    final String tail = highlightTail != null && english.endsWith(highlightTail!)
        ? highlightTail!
        : '';

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.borderActive.withValues(alpha: 0.55)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 4,
            height: 48,
            decoration: BoxDecoration(
              color: colors.accent,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text.rich(
                  TextSpan(
                    children: <InlineSpan>[
                      TextSpan(
                        text: head,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          height: 1.35,
                        ),
                      ),
                      if (tail.isNotEmpty)
                        TextSpan(
                          text: tail,
                          style: TextStyle(
                            color: colors.accent,
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            height: 1.35,
                          ),
                        ),
                    ],
                  ),
                ),
                if (chinese.trim().isNotEmpty) ...<Widget>[
                  const SizedBox(height: 4),
                  Text(
                    chinese,
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 13,
                      height: 1.3,
                    ),
                  ),
                ],
              ],
            ),
          ),
          Column(
            children: <Widget>[
              Text(
                indexLabel,
                style: TextStyle(
                  color: colors.textMuted,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: onToggleFavorite,
                icon: Icon(
                  favorited ? Icons.star_rounded : Icons.star_outline_rounded,
                  color: favorited ? colors.accent : colors.textMuted,
                  size: 20,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
