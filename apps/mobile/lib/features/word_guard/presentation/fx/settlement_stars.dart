import '../../../shared/audio/reward_preferences.dart';
import 'package:flutter/material.dart';

/// 关卡结算三星：按星级依次砸入，未得星为灰色（1200ms）。
class SettlementStars extends StatefulWidget {
  const SettlementStars({
    required this.stars,
    this.size = 34,
    super.key,
  });

  /// 0–3。
  final int stars;
  final double size;

  @override
  State<SettlementStars> createState() => _SettlementStarsState();
}

class _SettlementStarsState extends State<SettlementStars>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (RewardPreferences.reduced || MediaQuery.disableAnimationsOf(context)) {
      _c.value = 1;
    } else if (_c.isDismissed) {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (BuildContext context, Widget? child) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (int i = 0; i < 3; i++) _star(index: i),
          ],
        );
      },
    );
  }

  Widget _star({required int index}) {
    final double start = index * 0.22;
    final double t = ((_c.value - start) / 0.42).clamp(0, 1);
    final bool earned = index < widget.stars;
    final double scale = earned ? Curves.easeOutBack.transform(t) : 1.0;
    return Transform.scale(
      scale: scale == 0 ? 0.001 : scale,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: widget.size * 0.08),
        child: Icon(
          earned ? Icons.star_rounded : Icons.star_outline_rounded,
          size: widget.size,
          color: earned ? const Color(0xFFF3C969) : const Color(0xFF6B7280),
        ),
      ),
    );
  }
}