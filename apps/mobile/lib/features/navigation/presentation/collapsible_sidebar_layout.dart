import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'sidebar_collapsed_provider.dart';

/// Row layout: [sidebar] + [content] where the sidebar can be hidden/shown.
///
/// Edge handle sits at the content seam: › expands when collapsed, ‹ collapses
/// when expanded (home keeps manual control; other pages auto-collapse via
/// [PadScaffold]). Long-press on the open rail still toggles as a fallback.
///
/// Hit testing matches [PadBackButton] reliability: opaque material button,
/// 44×44 minimum, elevated above scrolling content so ListView/PageView
/// gestures cannot swallow the tap.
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
                clipBehavior: Clip.none,
                children: <Widget>[
                  Positioned.fill(child: content),
                  if (!forceExpanded)
                    Positioned(
                      left: 0,
                      top: 0,
                      bottom: 0,
                      width: 48,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: _SidebarEdgeHandle(
                          collapsed: collapsed,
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
  const _SidebarEdgeHandle({
    required this.onTap,
    this.collapsed = true,
  });

  final VoidCallback onTap;
  final bool collapsed;

  @override
  Widget build(BuildContext context) {
    final String label = collapsed ? '展开侧边栏' : '收起侧边栏';
    return Tooltip(
      message: label,
      waitDuration: const Duration(milliseconds: 400),
      child: Semantics(
        button: true,
        label: label,
        child: Material(
          key: CollapsibleSidebarLayout.handleKey,
          // Always a light coral so the edge slider stays noticeable on dark UI.
          color: const Color(0xFFFFD6CF),
          elevation: 6,
          shadowColor: Colors.black.withValues(alpha: 0.35),
          shape: RoundedRectangleBorder(
            side: BorderSide(
              color: const Color(0xFFF26D5B).withValues(alpha: 0.55),
            ),
            borderRadius: const BorderRadius.horizontal(
              right: Radius.circular(12),
            ),
          ),
          // Opaque hit target: do not let scrollables under the seam win.
          child: InkWell(
            onTap: onTap,
            customBorder: const RoundedRectangleBorder(
              borderRadius: BorderRadius.horizontal(
                right: Radius.circular(12),
              ),
            ),
            child: SizedBox(
              width: 44,
              height: 72,
              child: Icon(
                collapsed
                    ? Icons.chevron_right_rounded
                    : Icons.chevron_left_rounded,
                size: 22,
                color: const Color(0xFFD94838),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
