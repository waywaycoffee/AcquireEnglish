import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/presentation/perf/frame_jank_meter.dart';
import '../../shared/presentation/perf/perf_layout_probe.dart';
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
///
/// Performance contract: the content column is given its final width on the
/// first frame after a toggle, so a collapse/expand costs **one** layout pass.
/// The slide is done with a paint-time [Transform] on the rail only; animating
/// the split width instead forced the whole page (lists, grids, network images)
/// to re-layout on every frame, which is what made the toggle feel janky.
/// The rail also stays mounted while collapsed so its state and preloaded
/// content survive the toggle.
class CollapsibleSidebarLayout extends ConsumerWidget {
  const CollapsibleSidebarLayout({
    required this.sidebar,
    required this.content,
    required this.sidebarExtent,
    super.key,
    this.forceExpanded = false,
  });

  final Widget sidebar;
  final Widget content;

  /// Laid-out width of [sidebar] (including its own margin), e.g. 72 for
  /// [AppNavRail] or 210/234 for [PadSidebar].
  final double sidebarExtent;

  /// e.g. feature tour needs the rail visible.
  final bool forceExpanded;

  static const Key handleKey = Key('sidebar-toggle-handle');

  /// Short enough to read as a slide, not as a slow animation.
  static const Duration slideDuration = Duration(milliseconds: 140);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void toggle() {
      final bool willExpand = ref.read(sidebarCollapsedProvider);
      // 计量器未启用时 beginTx 是空操作。
      FrameJankMeter.beginTx(willExpand ? 'sidebar.expand' : 'sidebar.collapse');
      ref.read(sidebarCollapsedProvider.notifier).toggle();
    }

    final bool collapsed =
        !forceExpanded && ref.watch(sidebarCollapsedProvider);
    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);
    final double extent = sidebarExtent;
    final double seamX = collapsed ? 0 : extent;

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: collapsed ? 0 : 1),
      duration: reduceMotion ? Duration.zero : slideDuration,
      curve: Curves.easeOutCubic,
      builder: (BuildContext context, double factor, Widget? _) {
        return Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            Positioned.fill(
              child: _contentLayer(
                seamX: seamX,
                extent: extent,
                child: FrameJankMeter.enabled
                    ? PerfLayoutProbe(name: 'shell.content', child: content)
                    : content,
              ),
            ),
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: extent,
              child: IgnorePointer(
                ignoring: collapsed,
                // Stays mounted (state and preloads survive the toggle) but is
                // taken out of painting/hit-testing once fully slid out.
                child: Offstage(
                  offstage: collapsed && factor <= 0.001,
                  child: ClipRect(
                    child: Transform.translate(
                      offset: Offset(-extent * (1 - factor), 0),
                      child: RepaintBoundary(
                        child: GestureDetector(
                          onLongPress: forceExpanded ? null : toggle,
                          child: sidebar,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (!forceExpanded)
              Positioned(
                left: seamX,
                top: 0,
                bottom: 0,
                width: 48,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: _SidebarEdgeHandle(
                    collapsed: collapsed,
                    onTap: toggle,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  /// 手机等窄屏（侧栏是一条导航条）用绘制期位移：内容整体右移、右侧被侧栏压住，
  /// 不触发布局。宽屏（平板侧栏）仍然让位排版，否则会白白压掉 220dp 内容。
  static const double _shiftInsteadOfReflowMaxExtent = 100;

  Widget _contentLayer({
    required double seamX,
    required double extent,
    required Widget child,
  }) {
    if (seamX == 0 && extent <= _shiftInsteadOfReflowMaxExtent) {
      return child;
    }
    if (extent <= _shiftInsteadOfReflowMaxExtent) {
      return ClipRect(
        child: Transform.translate(
          offset: Offset(seamX, 0),
          child: child,
        ),
      );
    }
    return Padding(
      padding: EdgeInsets.only(left: seamX),
      child: child,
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
