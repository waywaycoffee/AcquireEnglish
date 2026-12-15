import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 一次奖励产出（糖果、碎片、盒子、弹珠、宠物）。
enum RewardKind { candy, shard, box, ball, pet, star, item, friendship, task }

class RewardEvent {
  const RewardEvent({
    required this.kind,
    required this.amount,
    this.label = '',
    this.source = '',
  });

  final RewardKind kind;
  final int amount;

  /// 宠物、道具或已完成任务的名称。
  final String label;

  /// 来源模块，用于埋点与区分文案（review / listening / reading ...）。
  final String source;

  @override
  String toString() => 'RewardEvent($kind, $amount, $label, $source)';
}

/// 全局奖励事件总线。学习模块发奖后推事件，界面统一在一个地方展示。
class RewardBus {
  final StreamController<RewardEvent> _controller =
      StreamController<RewardEvent>.broadcast();

  Stream<RewardEvent> get stream => _controller.stream;

  void completeTask(String label) {
    emit(
      RewardEvent(
        kind: RewardKind.task,
        amount: 1,
        label: label,
        source: 'lesson',
      ),
    );
  }

  void emit(RewardEvent event) {
    if (_controller.isClosed) return;
    _controller.add(event);
  }

  void emitAll(Iterable<RewardEvent> events) {
    for (final RewardEvent event in events) {
      emit(event);
    }
  }

  void dispose() {
    _controller.close();
  }
}

final Provider<RewardBus> rewardBusProvider = Provider<RewardBus>((ref) {
  final RewardBus bus = RewardBus();
  ref.onDispose(bus.dispose);
  return bus;
});

/// 设置项：奖励提示开关，默认开。
class RewardToastEnabled extends Notifier<bool> {
  @override
  bool build() => true;

  void set(bool value) => state = value;

  void toggle() => state = !state;
}

final NotifierProvider<RewardToastEnabled, bool> rewardToastEnabledProvider =
    NotifierProvider<RewardToastEnabled, bool>(RewardToastEnabled.new);
