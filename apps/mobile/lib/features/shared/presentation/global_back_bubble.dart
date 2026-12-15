import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'secondary_route.dart';

/// 页面可以临时把全局返回把手藏起来（比如全屏手势操作的游戏）。
final ValueNotifier<bool> globalBackBubbleSuppressed = ValueNotifier<bool>(
  false,
);

/// 全局返回侧边键：只要还能回退，屏幕左缘就常驻一个返回把手。
///
/// 为什么不做成标题栏按钮：全项目 160 个 Scaffold 里只有 75 个带 AppBar，
/// 剩下八十多个页面（详情、报告、练习、导入……）根本没有标题栏，
/// 逐个补 `leading` 既慢又容易漏。这里挂在 `MaterialApp.builder` 上，
/// 覆盖所有路由与 `Navigator.push` 出来的页面，位置固定在左缘中上部，
/// 不会和标题栏的返回箭头、页面内的按钮重叠。
class GlobalBackBubble extends StatefulWidget {
  const GlobalBackBubble({
    required this.navigatorKey,
    required this.probe,
    super.key,
  });

  final GlobalKey<NavigatorState> navigatorKey;
  final RouteStackProbe probe;

  @override
  State<GlobalBackBubble> createState() => _GlobalBackBubbleState();
}

class _GlobalBackBubbleState extends State<GlobalBackBubble> {
  bool _visible = false;
  bool _stuckSecondary = false;

  @override
  void initState() {
    super.initState();
    widget.probe.ticks.addListener(_sync);
    globalBackBubbleSuppressed.addListener(_sync);
    WidgetsBinding.instance.addPostFrameCallback((_) => _sync());
  }

  @override
  void dispose() {
    widget.probe.ticks.removeListener(_sync);
    globalBackBubbleSuppressed.removeListener(_sync);
    super.dispose();
  }

  void _sync() {
    if (!mounted) return;
    final bool suppressed = globalBackBubbleSuppressed.value;
    final bool canPop = widget.probe.canPopPage;
    final String path = currentRoutePath(context) ?? '';
    final bool stuckSecondary = !suppressed &&
        widget.probe.topIsFullPage &&
        !canPop &&
        isSecondaryPagePath(path);
    final bool next = !suppressed && (canPop || stuckSecondary);
    if (next == _visible && stuckSecondary == _stuckSecondary) return;
    setState(() {
      _visible = next;
      _stuckSecondary = stuckSecondary;
    });
  }

  void _back() {
    HapticFeedback.selectionClick();
    if (_stuckSecondary) {
      popOrReturnPrimary(context);
    } else {
      final NavigatorState? nav = widget.navigatorKey.currentState;
      if (nav != null && nav.canPop()) nav.maybePop();
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _sync();
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_visible) return const SizedBox.shrink();
    final double top = MediaQuery.paddingOf(context).top;
    return Positioned(
      left: 0,
      top: top + MediaQuery.sizeOf(context).height * 0.26,
      child: Semantics(
        button: true,
        label: '返回上一页',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _back,
          child: Container(
            width: 30,
            height: 76,
            decoration: const BoxDecoration(
              color: Color(0xB3161A14),
              borderRadius: BorderRadius.horizontal(right: Radius.circular(18)),
              boxShadow: <BoxShadow>[
                BoxShadow(color: Color(0x40000000), blurRadius: 8),
              ],
            ),
            child: const Icon(
              Icons.chevron_left_rounded,
              size: 26,
              color: Colors.white,
            ),
          ),
        ),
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
