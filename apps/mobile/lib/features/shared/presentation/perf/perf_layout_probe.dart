import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'frame_jank_meter.dart';

/// 只做计数、不改变布局的透明代理：把子树每次 `performLayout` 报给
/// [FrameJankMeter]，用来量化"一次交互让整页重排几次"。
///
/// 侧栏收起/展开这类交互，旧实现是每帧都改宽度（= 每帧整页重排一次），
/// 新实现应该只有 1 次。计数只在 [FrameJankMeter.enabled] 时开启。
class PerfLayoutProbe extends SingleChildRenderObjectWidget {
  const PerfLayoutProbe({required this.name, super.child, super.key});

  /// 仅用于日志可读性，目前计量器不按 name 分组。
  final String name;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _ProbeRenderBox(name);
}

class _ProbeRenderBox extends RenderProxyBox {
  _ProbeRenderBox(this.name);

  /// 用于把"这一次重排花了多久"单独记一行日志。
  final String name;

  @override
  void performLayout() {
    FrameJankMeter.countLayout();
    final Stopwatch sw = Stopwatch()..start();
    super.performLayout();
    sw.stop();
    FrameJankMeter.layoutCost(name, sw.elapsedMicroseconds);
  }
}
