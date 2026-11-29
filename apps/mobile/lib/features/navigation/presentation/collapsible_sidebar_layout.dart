import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/presentation/pad/app_design_tokens.dart';
import 'sidebar_collapsed_provider.dart';

/// Row layout: [sidebar] + [content] where the sidebar can be hidden/shown.
///
/// Pencil shells do not float a ‹ between an open rail and the page. The edge
/// handle appears only when the rail is collapsed (› to restore). Collapse from
/// an open rail via long-press on the rail logo / sidebar header (callers that
/// need an always-visible control can still toggle [sidebarCollapsedProvider]).
class CollapsibleSidebarLayout extends ConsumerWidget {
  const CollapsibleSidebarLayout({
    required this.sidebar,
    required this.content,
    super.key,
    this.forceExpanded = false,
  });

  final Widget sidebar;
  final Widget content;

  /// e.g. feature tour needs the rail visible.
  final bool forceExpanded;

  static const Key handleKey = Key('sidebar-toggle-handle');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool collapsed =
        !forceExpanded && ref.watch(sidebarCollapsedProvider);
    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: collapsed ? 0 : 1),
      duration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      builder: (BuildContext context, double factor, Widget? _) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (factor > 0.001)
              ClipRect(
                child: Align(
                  alignment: Alignment.centerLeft,
                  widthFactor: factor,
                  child: GestureDetector(
                    onLongPress: forceExpanded
                        ? null
                        : () => ref
                            .read(sidebarCollapsedProvider.notifier)
                            .toggle(),
                    child: sidebar,
                  ),
                ),
              ),
            Expanded(
              child: Stack(
                children: <Widget>[
                  Positioned.fill(child: content),
                  if (!forceExpanded && collapsed)
                    Positioned(
                      left: 0,
                      top: 0,
                      bottom: 0,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: _SidebarEdgeHandle(
                          onTap: () => ref
                              .read(sidebarCollapsedProvider.notifier)
                              .toggle(),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _SidebarEdgeHandle extends StatelessWidget {
  const _SidebarEdgeHandle({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    const String label = '展开侧边栏';
    return Tooltip(
      message: label,
      waitDuration: const Duration(milliseconds: 400),
      child: Semantics(
        button: true,
        label: label,
        child: Material(
          key: CollapsibleSidebarLayout.handleKey,
          color: AppDesignTokens.appWhite.withValues(alpha: 0.92),
          elevation: 1.5,
          shadowColor: Colors.black.withValues(alpha: 0.35),
          shape: RoundedRectangleBorder(
            side: BorderSide(
              color: AppDesignTokens.borderGray.withValues(alpha: 0.8),
            ),
            borderRadius: const BorderRadius.horizontal(
              right: Radius.circular(12),
            ),
          ),
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
              width: 22,
              height: 56,
              child: Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: AppDesignTokens.navAccent,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
