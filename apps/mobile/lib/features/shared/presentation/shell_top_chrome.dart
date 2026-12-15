import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../navigation/presentation/navigation_destination.dart';
import '../../navigation/presentation/sidebar_collapsed_provider.dart';
import 'pad/app_design_tokens.dart';
import 'pad/pad_top_bar.dart';
import 'secondary_route.dart';

/// 本地文件 hub (frame 02). `/local-files` stays the import deep-link.
const String kLocalFilesHubRoute = '/library/local-files';

/// Pencil shell header: optional back (reveals left rail) + search + files.
class ShellTopChrome extends ConsumerWidget {
  const ShellTopChrome({
    super.key,
    this.searchHint = '搜索',
    this.onSearchTap,
    this.onFilesTap,
    this.onBack,
    this.showNotifications = true,
    this.filesLabeled = false,
    this.showSidebarBack = true,
  });

  final String searchHint;
  final VoidCallback? onSearchTap;
  final VoidCallback? onFilesTap;
  final bool showNotifications;

  /// 返回上一页。给到就当作真正的返回（例如视频库 → 看看），
  /// 不再是「展开侧栏」那个点了没反应的箭头。
  final VoidCallback? onBack;

  /// Pencil video-home: show「本地文件」caption under the folder icon.
  final bool filesLabeled;

  /// When the left rail is collapsed, show a back control that expands it.
  final bool showSidebarBack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool railCollapsed = ref.watch(sidebarCollapsedProvider);
    final String? path = currentRoutePath(context);
    final VoidCallback? onBack = this.onBack;
    final bool needsBack = onBack != null ||
        (path != null && isSecondaryPagePath(path));
    final bool showRail = !needsBack && showSidebarBack && railCollapsed;

    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 12),
      child: Row(
        children: <Widget>[
          if (needsBack) ...<Widget>[
            PadBackButton(
              tooltip: '返回',
              onPressed: onBack ?? () => popOrReturnPrimary(context),
            ),
            const SizedBox(width: 8),
          ] else if (showRail) ...<Widget>[
            PadBackButton(
              tooltip: '打开导航',
              revealSidebarOnlyWhenCollapsed: true,
              onPressed: () {},
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Material(
              color: AppDesignTokens.appWhite,
              borderRadius: BorderRadius.circular(22),
              child: InkWell(
                borderRadius: BorderRadius.circular(22),
                onTap: onSearchTap ??
                    () {
                      context.go(AppNavDestination.library.route);
                    },
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                  child: Row(
                    children: <Widget>[
                      Icon(
                        Icons.search_rounded,
                        size: 20,
                        color: AppDesignTokens.textSecondary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          searchHint,
                          style: TextStyle(
                            color: AppDesignTokens.textSecondary,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
          if (filesLabeled)
            _LabeledFilesButton(
              onTap: onFilesTap ?? () => context.push(kLocalFilesHubRoute),
            )
          else
            _ChromeIconButton(
              icon: Icons.folder_outlined,
              tooltip: '本地文件',
              onTap: onFilesTap ?? () => context.push(kLocalFilesHubRoute),
            ),
          if (showNotifications)
            _ChromeIconButton(
              icon: Icons.notifications_none_rounded,
              tooltip: '通知',
              onTap: () => context.push(AppNavDestination.settings.route),
            ),
        ],
      ),
    );
  }
}

class _LabeledFilesButton extends StatelessWidget {
  const _LabeledFilesButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: '本地文件',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                Icons.folder_outlined,
                size: 22,
                color: AppDesignTokens.textPrimary,
              ),
              const SizedBox(height: 2),
              Text(
                '本地文件',
                style: TextStyle(
                  color: AppDesignTokens.textSecondary,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ChromeIconButton extends StatelessWidget {
  const _ChromeIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onTap,
      icon: Icon(icon, color: AppDesignTokens.textPrimary),
    );
  }
}
