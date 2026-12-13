import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'frame_jank_meter.dart';

/// 量「一块子树从挂载到完成第一次布局」花了多久 —— 也就是首次进页面时
/// 建这棵 widget 树的一次性成本。
///
/// 为什么需要它：PerfLayoutProbe 记的是「代理自己 performLayout 的耗时」，
/// 包含子树布局，但子树**挂载/构建**发生在更早的 element mount 阶段，
/// 所以重页面首次进入时会出现「父级布局 180ms，子节拍却都 <8ms」的黑洞。
/// 这个探针从 `attach` 起表，到第一次 `performLayout` 结束落一行
/// `mount.<name>=NNNms`，把这部分成本按区块摊开。
///
/// 只在 [FrameJankMeter.enabled] 时计时，正式包零开销。
class PerfMountProbe extends SingleChildRenderObjectWidget {
  const PerfMountProbe({required this.name, super.child, super.key});

  final String name;

  @override
  RenderObject createRenderObject(BuildContext context) => _MountBox(name);
}

class _MountBox extends RenderProxyBox {
  _MountBox(this.name);

  final String name;
  Stopwatch? _sw;
  bool _done = false;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    if (FrameJankMeter.enabled && !_done) {
      _sw = Stopwatch()..start();
    }
  }

  @override
  void performLayout() {
    super.performLayout();
    final Stopwatch? sw = _sw;
    if (sw == null) return;
    _sw = null;
    _done = true;
    FrameJankMeter.note('mount.$name=${sw.elapsedMilliseconds}ms');
  }
}
