import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart';

/// 视频播放的总闸门。
///
/// 背景：页面里嵌着视频时，用户点到别的页面（推入新路由）或把 App 切到后台，
/// 原来的页面并不会 dispose，`media_kit` 的播放器会继续出声——用户看到的是
/// “界面已经走了，声音还在”。
///
/// 这里维护一份“正在显像的视频播放器”名单：
/// - 视频页面 / 弹层创建播放器后 `attach`，销毁时 `detach`；
/// - 任何路由入栈、以及 App 进入非前台，都对名单里的播放器统一 `pause`。
///
/// 只登记真正出画面的播放器。纯音频（口语跟读、听力、发音）不登记，
/// 免得把“后台继续听”的能力一起关掉。
class VideoPlaybackGuard {
  VideoPlaybackGuard._();

  static final VideoPlaybackGuard instance = VideoPlaybackGuard._();

  final Set<Player> _players = <Player>{};

  /// 最近一次被路由切换打断的播放器，供调试日志用。
  Player? lastInterrupted;

  void attach(Player player) {
    _players.add(player);
  }

  void detach(Player player) {
    _players.remove(player);
    if (identical(lastInterrupted, player)) lastInterrupted = null;
  }

  /// 暂停所有登记在册、且当前在播的视频播放器。
  Future<void> pauseAll(String reason) async {
    if (_players.isEmpty) return;
    for (final Player player in _players.toList()) {
      try {
        if (!player.state.playing) continue;
        lastInterrupted = player;
        if (kDebugMode) {
          debugPrint('[video-guard] pause for $reason');
        }
        await player.pause();
      } catch (error) {
        if (kDebugMode) {
          debugPrint('[video-guard] pause failed: $error');
        }
      }
    }
  }
}

/// 路由一发生切换就掐断视频声音。
///
/// 放在根 Navigator 的 observers 里，弹层（`showModalBottomSheet` /
/// `showDialog`）和普通页面推入都会走这里。
class VideoPlaybackRouteObserver extends NavigatorObserver {

  void _pause(String reason) {
    unawaited(VideoPlaybackGuard.instance.pauseAll(reason));
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _pause('didPush');
    super.didPush(route, previousRoute);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _pause('didPop');
    super.didPop(route, previousRoute);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    _pause('didReplace');
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _pause('didRemove');
    super.didRemove(route, previousRoute);
  }
}

/// App 进入后台 / 被系统回收前，把视频声音停掉。
class VideoPlaybackLifecycleGuard with WidgetsBindingObserver {
  VideoPlaybackLifecycleGuard._();

  static final VideoPlaybackLifecycleGuard instance =
      VideoPlaybackLifecycleGuard._();

  bool _registered = false;

  void register() {
    if (_registered) return;
    WidgetsBinding.instance.addObserver(this);
    _registered = true;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      unawaited(VideoPlaybackGuard.instance.pauseAll('lifecycle:${state.name}'));
    }
  }
}

/// 视频画面被“藏起来”时暂停声音。
///
/// 底部 tab 用的是 StatefulShellRoute，切走的分支不会销毁、只是被 IndexedStack
/// 收起，路由回调也不会触发，所以还要盯住 TickerMode：一旦当前子树被标记为
/// 不可见（被 IndexedStack 藏起、被 Offstage 包住），就把登记的视频播放器暂停。
class PauseVideoWhenHidden extends StatefulWidget {
  const PauseVideoWhenHidden({super.key, required this.child});

  final Widget child;

  @override
  State<PauseVideoWhenHidden> createState() => _PauseVideoWhenHiddenState();
}

class _PauseVideoWhenHiddenState extends State<PauseVideoWhenHidden> {
  bool _visible = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bool visible = TickerMode.of(context);
    if (_visible == visible) return;
    _visible = visible;
    if (!visible) {
      unawaited(VideoPlaybackGuard.instance.pauseAll('ticker:off'));
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
