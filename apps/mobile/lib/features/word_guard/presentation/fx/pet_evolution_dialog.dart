import 'package:flutter/material.dart';

import '../../domain/word_guard_assets.dart';
import '../../domain/word_guard_collectibles.dart';

/// 进化演出（2.0s，可点击跳过跳到终态）。
///
/// 调用方必须**先把形态落盘**再展示本对话框，避免动画中途进程被杀导致形态丢失。
Future<void> showPetEvolutionDialog(
  BuildContext context, {
  required WordGuardPetDef pet,
  required int fromTier,
  required int toTier,
  required int atkBefore,
  required int atkAfter,
  required int hpBefore,
  required int hpAfter,
}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.black54,
    transitionDuration: Duration.zero,
    pageBuilder: (BuildContext context, Animation<double> a, Animation<double> b) {
      return _PetEvolutionView(
        pet: pet,
        fromTier: fromTier,
        toTier: toTier,
        atkBefore: atkBefore,
        atkAfter: atkAfter,
        hpBefore: hpBefore,
        hpAfter: hpAfter,
      );
    },
  );
}

class _PetEvolutionView extends StatefulWidget {
  const _PetEvolutionView({
    required this.pet,
    required this.fromTier,
    required this.toTier,
    required this.atkBefore,
    required this.atkAfter,
    required this.hpBefore,
    required this.hpAfter,
  });

  final WordGuardPetDef pet;
  final int fromTier;
  final int toTier;
  final int atkBefore;
  final int atkAfter;
  final int hpBefore;
  final int hpAfter;

  @override
  State<_PetEvolutionView> createState() => _PetEvolutionViewState();
}

class _PetEvolutionViewState extends State<_PetEvolutionView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2000),
  )..forward();
  bool _skipped = false;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _skip() {
    if (_skipped) return;
    _skipped = true;
    _c.value = 1;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final bool reduceMotion = MediaQuery.of(context).disableAnimations;
    if (reduceMotion && _c.value < 1) {
      _c.value = 1;
    }
    final String portrait = WordGuardAssets.petPortrait(widget.pet.id);
    final Color cocoon = widget.toTier >= 3
        ? const Color(0xFFF3C969)
        : const Color(0xFFB7E4C7);

    return GestureDetector(
      onTap: _skip,
      behavior: HitTestBehavior.opaque,
      child: AnimatedBuilder(
        animation: _c,
        builder: (BuildContext context, Widget? child) {
          final double t = _c.value;
          // 0.00–0.20 光茧包裹；0.20–0.50 剪影变形；0.50–0.65 炸开；
          // 0.65–0.85 新形态就位；0.85–1.00 属性条拉满。
          final double wrap = Curves.easeOutCubic.transform((t / 0.20).clamp(0, 1));
          final double morph = ((t - 0.20) / 0.30).clamp(0, 1);
          final double burst = ((t - 0.50) / 0.15).clamp(0, 1);
          final double settle = Curves.easeOutBack.transform(
            ((t - 0.65) / 0.20).clamp(0, 1),
          );
          final double bars = ((t - 0.85) / 0.15).clamp(0, 1);

          final double dim = 0.60 * wrap * (1 - burst);
          final double petScale = t < 0.65
              ? 1 - 0.25 * wrap + 0.06 * morph
              : (0.7 + 0.3 * settle) * 1.0;
          final double petOpacity = t < 0.50 ? 1 - 0.35 * morph : 1.0;

          return Stack(
            fit: StackFit.expand,
            children: <Widget>[
              Container(color: Colors.black.withValues(alpha: dim)),
              if (burst > 0 && burst < 1)
                Center(
                  child: Container(
                    width: 80 + 320 * burst,
                    height: 80 + 320 * burst,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.85 * (1 - burst)),
                        width: 3,
                      ),
                    ),
                  ),
                ),
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Stack(
                      alignment: Alignment.center,
                      children: <Widget>[
                        Transform.scale(
                          scale: petScale,
                          child: Opacity(
                            opacity: petOpacity,
                            child: Image.asset(
                              portrait,
                              width: 180,
                              height: 180,
                              errorBuilder: (
                                BuildContext context,
                                Object error,
                                StackTrace? stack,
                              ) {
                                return Text(
                                  widget.pet.emoji,
                                  style: const TextStyle(fontSize: 96),
                                );
                              },
                            ),
                          ),
                        ),
                        if (wrap > 0 && burst < 1)
                          Container(
                            width: 150 + 60 * wrap,
                            height: 150 + 60 * wrap,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: RadialGradient(
                                colors: <Color>[
                                  cocoon.withValues(alpha: 0.85 * (1 - burst)),
                                  cocoon.withValues(alpha: 0.20 * (1 - burst)),
                                  Colors.transparent,
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    Opacity(
                      opacity: t > 0.62 ? ((t - 0.62) / 0.2).clamp(0, 1) : 0,
                      child: Column(
                        children: <Widget>[
                          Text(
                            '${widget.pet.name} · T${widget.toTier}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 20,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Center(
                            child: _Bar(
                              label: '攻击',
                              ratio: bars,
                              from: widget.atkBefore,
                              to: widget.atkAfter,
                              color: const Color(0xFFE88C6F),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Center(
                            child: _Bar(
                              label: '生命',
                              ratio: bars,
                              from: widget.hpBefore,
                              to: widget.hpAfter,
                              color: const Color(0xFF6FB1C7),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (t < 1)
                const Positioned(
                  bottom: 40,
                  left: 0,
                  right: 0,
                  child: Text(
                    '点击跳过',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white54, fontSize: 12),
                  ),
                ),
              if (t >= 1)
                Positioned(
                  bottom: 40,
                  left: 40,
                  right: 40,
                  child: FilledButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('完成'),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({
    required this.label,
    required this.ratio,
    required this.from,
    required this.to,
    required this.color,
  });

  final String label;
  final double ratio;
  final int from;
  final int to;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        SizedBox(
          width: 44,
          child: Text(
            label,
            style: const TextStyle(color: Colors.white70, fontSize: 12),
          ),
        ),
        Container(
          width: 180,
          height: 8,
          decoration: BoxDecoration(
            color: Colors.white24,
            borderRadius: BorderRadius.circular(4),
          ),
          child: FractionallySizedBox(
            alignment: Alignment.centerLeft,
            widthFactor: (0.35 + 0.65 * ratio).clamp(0, 1),
            child: Container(
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          '${(from + (to - from) * ratio).round()}',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}