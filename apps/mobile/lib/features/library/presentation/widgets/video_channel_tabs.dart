import 'package:flutter/material.dart';

import '../../../shared/presentation/pad/app_design_tokens.dart';

/// Video-library shelves. Channel catalogs are the three visible tabs.
enum LibraryShelfTab { bilibili, englishBrowse, drama, youtube, dubbing }

/// B站 / 油管 / 美剧. 全英可逛 and 配音 stay in the overflow menu.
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
      ];

  bool get _extraSelected =>
      selected == LibraryShelfTab.englishBrowse ||
      selected == LibraryShelfTab.dubbing;

  @override
  Widget build(BuildContext context) {
    final Color accent = AppDesignTokens.isDark
        ? AppDesignTokens.brandGreen
        : AppDesignTokens.brandGreenDark;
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
            for (final (LibraryShelfTab tab, String label) in channels)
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
            PopupMenuButton<LibraryShelfTab>(
              tooltip: '更多',
              color: AppDesignTokens.appWhite,
              icon: Icon(
                Icons.more_horiz_rounded,
                color: _extraSelected ? accent : AppDesignTokens.textSecondary,
              ),
              onSelected: onSelected,
              itemBuilder: (BuildContext context) {
                return <PopupMenuEntry<LibraryShelfTab>>[
                  _extraItem(
                    LibraryShelfTab.englishBrowse,
                    '全英可逛',
                    accent,
                  ),
                  if (showDubbing)
                    _extraItem(LibraryShelfTab.dubbing, '趣配音', accent),
                ];
              },
            ),
          ],
        ),
      ),
    );
  }

  PopupMenuItem<LibraryShelfTab> _extraItem(
    LibraryShelfTab tab,
    String label,
    Color accent,
  ) {
    final bool on = selected == tab;
    return PopupMenuItem<LibraryShelfTab>(
      value: tab,
      child: Text(
        label,
        style: TextStyle(
          color: on ? accent : AppDesignTokens.textPrimary,
          fontWeight: on ? FontWeight.w800 : FontWeight.w600,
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
                fontSize: 15,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              height: 3,
              width: selected ? 28 : 0,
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
