import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import 'secondary_route.dart';

/// 页面可以临时把全局返回把手藏起来（比如全屏手势操作的游戏）。
final ValueNotifier<bool> globalBackBubbleSuppressed = ValueNotifier<bool>(
  false,
);

/// Reserve a top row only when the current page has no leading back control.
/// Keep the navigator mounted at the same position while the stack changes.
class GlobalBackBubble extends StatefulWidget {
  const GlobalBackBubble({
    required this.router,
    required this.probe,
    required this.child,
    super.key,
  });
  final GoRouter router;
  final RouteStackProbe probe;
  final Widget child;
  @override
  State<GlobalBackBubble> createState() => _GlobalBackBubbleState();
}

class _GlobalBackBubbleState extends State<GlobalBackBubble> {
  bool _visible = false;
  bool _pending = false;
  NavigatorState? _nested;
  void _subscribe(bool add) {
    for (final Listenable listenable in [
      widget.probe.ticks,
      widget.router.routerDelegate,
      globalBackBubbleSuppressed,
    ]) {
      if (add) {
        listenable.addListener(_schedule);
      } else {
        listenable.removeListener(_schedule);
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _subscribe(true);
    _schedule();
  }

  @override
  void didUpdateWidget(GlobalBackBubble old) {
    super.didUpdateWidget(old);
    if (widget.router != old.router || widget.probe != old.probe) {
      old.router.routerDelegate.removeListener(_schedule);
      old.probe.ticks.removeListener(_schedule);
      globalBackBubbleSuppressed.removeListener(_schedule);
      _subscribe(true);
    }
    _schedule();
  }

  @override
  void dispose() {
    _subscribe(false);
    super.dispose();
  }

  void _schedule() {
    if (_pending) return;
    _pending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _pending = false;
      if (mounted) _sync();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _sync() {
    final PageRoute<dynamic>? page = widget.probe.currentPage;
    final String path =
        widget.router.routerDelegate.currentConfiguration.uri.path;
    bool hasBack = false;
    _nested = null;
    void inspect(Element element) {
      if (hasBack) return;
      final Widget w = element.widget;
      if (w is Offstage && w.offstage) return;
      // 模块根上的「打开导航」也是左箭头造型，但它是抽屉入口、不是返回；
      // 跳过它，让这类页面照样补一条真正的返回。
      if (w is Tooltip && w.message == '打开导航') return;
      if (w is Navigator && element is StatefulElement) {
        final NavigatorState nav = element.state as NavigatorState;
        if (nav.canPop()) _nested = nav;
      }
      if (w is BackButton ||
          w is CloseButton ||
          w is Icon &&
              const <IconData>[
                Icons.arrow_back,
                Icons.arrow_back_ios,
                Icons.arrow_back_ios_new,
                Icons.arrow_back_rounded,
                Icons.arrow_back_ios_new_rounded,
                Icons.chevron_left,
                Icons.chevron_left_rounded,
              ].contains(w.icon)) {
        final RenderObject? box = element.findRenderObject();
        if (box is RenderBox && box.attached && box.hasSize) {
          final Offset pos = box.localToGlobal(
            Offset.zero,
            ancestor: page?.subtreeContext?.findRenderObject(),
          );
          if (pos.dx >= -1 &&
              pos.dx < 100 &&
              pos.dy >= -1 &&
              pos.dy < MediaQuery.paddingOf(context).top + 76) {
            hasBack = true;
            return;
          }
        }
      }
      element.visitChildren(inspect);
    }

    if (page != null && !globalBackBubbleSuppressed.value) {
      page.subtreeContext?.visitChildElements(inspect);
    }
    final bool next =
        page != null &&
        !globalBackBubbleSuppressed.value &&
        !hasBack &&
        (widget.probe.canPopPage ||
            _nested != null ||
            isSecondaryPagePath(path) ||
            isPrimaryPagePath(path) && path != '/home');
    if (_visible != next) setState(() => _visible = next);
  }

  Future<void> _back() async {
    HapticFeedback.selectionClick();
    final String path =
        widget.router.routerDelegate.currentConfiguration.uri.path;
    // 先尝试弹栈；页面里若有 PopScope 之类拦下 pop，再退回到「跳一级路由」，
    // 保证这个按钮点了永远有反应。
    bool popped = false;
    final NavigatorState? nav = _nested;
    if (nav != null && nav.mounted && nav.canPop()) {
      popped = await nav.maybePop();
    } else if (widget.probe.canPopPage) {
      final NavigatorState? root =
          widget.router.routerDelegate.navigatorKey.currentState;
      if (root != null && root.canPop()) popped = await root.maybePop();
    }
    if (!popped && path.isNotEmpty) {
      widget.router.go(
        isPrimaryPagePath(path) ? '/home' : primaryRouteFor(path),
      );
    }
    _schedule();
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Column(
        children: [
          if (_visible)
            SafeArea(
              bottom: false,
              child: Material(
                color: Theme.of(context).colorScheme.surface,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: IconButton(
                    key: const Key('global-top-back'),
                    icon: const Icon(
                      Icons.arrow_back_rounded,
                      semanticLabel: '返回上一页',
                    ),
                    onPressed: _back,
                  ),
                ),
              ),
            ),
          Expanded(
            key: const ValueKey('page-stack'),
            child: MediaQuery.removePadding(
              context: context,
              removeTop: _visible,
              child: NotificationListener<NavigationNotification>(
                onNotification: (n) {
                  _schedule();
                  return false;
                },
                child: widget.child,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 监听路由栈变化，把栈深变化转成一次重建信号。
///
/// GoRouter 只负责它自己 pages 的栈，而项目里大量详情页是
/// `Navigator.push` 推上去的，`router.canPop()` 对这些页面永远是 false。
/// 挂在根 Navigator 上的 observer 两种来源都能收到，所以统一走它。
///
/// 同时只把「最上层是整页路由」算作可返回：底部弹层、对话框都是
/// PopupRoute，它们盖住页面时不该在左缘冒出一个返回键。
class RouteStackProbe extends NavigatorObserver {
  RouteStackProbe();

  final ValueNotifier<int> ticks = ValueNotifier<int>(0);

  final List<Route<dynamic>> _routes = <Route<dynamic>>[];

  PageRoute<dynamic>? get currentPage =>
      topIsFullPage ? _routes.last as PageRoute<dynamic> : null;

  bool get canPopPage =>
      _routes.length > 1 && _routes.last is PageRoute<dynamic>;

  /// True when the top route is a full page (not a dialog or sheet).
  bool get topIsFullPage =>
      _routes.isNotEmpty && _routes.last is PageRoute<dynamic>;

  void _bump() {
    ticks.value = ticks.value + 1;
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _routes.add(route);
    _bump();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _routes.remove(route);
    _bump();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _routes.remove(route);
    _bump();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (oldRoute != null) _routes.remove(oldRoute);
    if (newRoute != null) _routes.add(newRoute);
    _bump();
  }
}

/// 全局单例：router 与 `MaterialApp.builder` 共用同一个探针。
final RouteStackProbe appRouteStackProbe = RouteStackProbe();
