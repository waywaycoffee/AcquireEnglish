import 'package:flutter/material.dart';

import '../../../shared/presentation/pad/app_design_tokens.dart';

/// Video-library shelves. Five visible channel tabs (no overflow menu).
enum LibraryShelfTab { bilibili, englishBrowse, drama, youtube, dubbing, earGrind }

/// B站 / 油管 / 美剧 / 全英 / 配音 / 磨耳朵 — all switchable on one bar.
class VideoChannelTabs extends StatelessWidget {
  const VideoChannelTabs({
    required this.selected,
    required this.onSelected,
    this.onOpenFiles,
    this.showDubbing = true,
    super.key,
  });

  final LibraryShelfTab selected;
  final ValueChanged<LibraryShelfTab> onSelected;
  final VoidCallback? onOpenFiles;
  final bool showDubbing;

  static const List<(LibraryShelfTab, String)> channels =
      <(LibraryShelfTab, String)>[
        (LibraryShelfTab.bilibili, 'B站'),
        (LibraryShelfTab.youtube, '油管'),
        (LibraryShelfTab.drama, '美剧'),
        (LibraryShelfTab.englishBrowse, '全英'),
        (LibraryShelfTab.dubbing, '配音'),
        (LibraryShelfTab.earGrind, '磨耳朵'),
      ];

  List<(LibraryShelfTab, String)> get _visibleChannels {
    if (showDubbing) return channels;
    return channels
        .where(((LibraryShelfTab, String) e) => e.$1 != LibraryShelfTab.dubbing)
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final Color accent = AppDesignTokens.isDark
        ? AppDesignTokens.brandGreen
        : AppDesignTokens.brandGreenDark;
    final List<(LibraryShelfTab, String)> tabs = _visibleChannels;
    return Material(
      color: AppDesignTokens.softWhite,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: AppDesignTokens.borderGray),
          ),
        ),
        child: Row(
          children: <Widget>[
            for (final (LibraryShelfTab tab, String label) in tabs)
              Expanded(
                child: _ChannelTabButton(
                  key: ValueKey<String>('video-channel-tab-${tab.name}'),
                  label: label,
                  selected: selected == tab,
                  accent: accent,
                  onTap: () => onSelected(tab),
                ),
              ),
            if (onOpenFiles != null)
              IconButton(
                tooltip: '本地文件',
                onPressed: onOpenFiles,
                icon: Icon(
                  Icons.folder_outlined,
                  color: AppDesignTokens.textSecondary,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ChannelTabButton extends StatelessWidget {
  const _ChannelTabButton({
    required this.label,
    required this.selected,
    required this.accent,
    required this.onTap,
    super.key,
  });

  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: selected
                    ? AppDesignTokens.textPrimary
                    : AppDesignTokens.textSecondary,
                fontSize: 14,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              height: 3,
              width: selected ? 22 : 0,
              decoration: BoxDecoration(
                color: accent,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
