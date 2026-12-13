import 'package:flutter/material.dart';

import 'study_shell_tokens.dart';

class StudyTopBar extends StatelessWidget {
  const StudyTopBar({
    required this.title,
    required this.onBack,
    this.onFavorite,
    this.isFavorite = false,
    this.lessonBadge,
    this.watchModeLabel,
    this.onToggleWatchMode,
    this.onEnableCourseMode,
    this.onOpenSubtitleSearch,
    this.videoOptions,
    super.key,
  });

  final String title;
  final Widget? videoOptions;
  final VoidCallback onBack;
  final VoidCallback? onFavorite;
  final bool isFavorite;
  final String? lessonBadge;

  /// `精听` / `追剧` chip; null hides the toggle.
  final String? watchModeLabel;
  final VoidCallback? onToggleWatchMode;

  /// Opens「开启课程学习模式」from the ⋯ more menu when set.
  /// When [videoOptions] is also set, course mode lives in that menu instead.
  final VoidCallback? onEnableCourseMode;

  /// Opens subtitle sentence/keyword search (top-right search icon).
  final VoidCallback? onOpenSubtitleSearch;

  @override
  Widget build(BuildContext context) {
    final StudyShellColors colors = StudyShellColors.of(context);
    final double topInset = MediaQuery.paddingOf(context).top;
    final bool showFallbackMore =
        videoOptions == null && onEnableCourseMode != null;
    return Container(
      color: colors.background,
      padding: EdgeInsets.fromLTRB(4, topInset + 2, 4, 4),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Row(
          children: <Widget>[
            IconButton(
              tooltip: '返回',
              onPressed: onBack,
              icon: Icon(
                Icons.chevron_left_rounded,
                color: colors.textPrimary,
                size: 30,
              ),
            ),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (lessonBadge != null)
                    Text(
                      lessonBadge!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textMuted,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                ],
              ),
            ),
            if (watchModeLabel != null && onToggleWatchMode != null)
              Padding(
                padding: const EdgeInsets.only(right: 2),
                child: Material(
                  color: watchModeLabel == '追剧'
                      ? colors.accent.withValues(alpha: 0.2)
                      : colors.chipIdle,
                  borderRadius: BorderRadius.circular(999),
                  child: InkWell(
                    key: const ValueKey<String>('player-watch-mode-toggle'),
                    onTap: onToggleWatchMode,
                    borderRadius: BorderRadius.circular(999),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      child: Text(
                        watchModeLabel!,
                        style: TextStyle(
                          color: watchModeLabel == '追剧'
                              ? colors.accent
                              : colors.textSecondary,
                          fontWeight: FontWeight.w800,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            if (onOpenSubtitleSearch != null)
              IconButton(
                key: const ValueKey<String>('player-subtitle-search'),
                tooltip: '搜索句子',
                onPressed: onOpenSubtitleSearch,
                icon: Icon(
                  Icons.search_rounded,
                  color: colors.textPrimary,
                  size: 22,
                ),
              ),
            if (videoOptions != null) videoOptions!,
            if (showFallbackMore)
              PopupMenuButton<String>(
                key: const ValueKey<String>('player-top-more'),
                tooltip: '更多',
                icon: Icon(
                  Icons.more_vert_rounded,
                  color: colors.textPrimary,
                  size: 22,
                ),
                onSelected: (String value) {
                  if (value == 'course_mode') {
                    onEnableCourseMode?.call();
                  }
                },
                itemBuilder: (BuildContext context) =>
                    const <PopupMenuEntry<String>>[
                  PopupMenuItem<String>(
                    value: 'course_mode',
                    child: Text('开启课程学习模式'),
                  ),
                ],
              ),
            IconButton(
              tooltip: '收藏',
              onPressed: onFavorite,
              icon: Icon(
                isFavorite
                    ? Icons.favorite_rounded
                    : Icons.favorite_border_rounded,
                color: isFavorite ? colors.favorite : colors.textPrimary,
                size: 22,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
