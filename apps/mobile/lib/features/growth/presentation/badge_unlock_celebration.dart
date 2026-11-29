import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../shared/audio/success_sfx.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../domain/growth_badge_catalog.dart';

/// Returns `wall` when user taps 查看勋章墙, otherwise `continue`.
Future<String> showBadgeUnlockCelebration(
  BuildContext context, {
  required GrowthBadgeView badge,
}) async {
  playSuccessSfx(SuccessSfxKind.fanfare);
  final String? result = await showGeneralDialog<String>(
    context: context,
    barrierDismissible: false,
    barrierLabel: 'badge-unlock',
    barrierColor: Colors.black.withValues(alpha: 0.72),
    transitionDuration: const Duration(milliseconds: 280),
    pageBuilder: (
      BuildContext dialogContext,
      Animation<double> animation,
      Animation<double> secondaryAnimation,
    ) {
      return _BadgeUnlockCelebrationBody(
        badge: badge,
        animation: animation,
        onContinue: () => Navigator.of(dialogContext).pop('continue'),
        onOpenWall: () => Navigator.of(dialogContext).pop('wall'),
      );
    },
    transitionBuilder: (
      BuildContext context,
      Animation<double> animation,
      Animation<double> secondaryAnimation,
      Widget child,
    ) {
      return FadeTransition(opacity: animation, child: child);
    },
  );
  return result ?? 'continue';
}

class _BadgeUnlockCelebrationBody extends StatefulWidget {
  const _BadgeUnlockCelebrationBody({
    required this.badge,
    required this.animation,
    required this.onContinue,
    required this.onOpenWall,
  });

  final GrowthBadgeView badge;
  final Animation<double> animation;
  final VoidCallback onContinue;
  final VoidCallback onOpenWall;

  @override
  State<_BadgeUnlockCelebrationBody> createState() =>
      _BadgeUnlockCelebrationBodyState();
}

class _BadgeUnlockCelebrationBodyState extends State<_BadgeUnlockCelebrationBody>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final GrowthBadgeView badge = widget.badge;
    return SafeArea(
      child: Center(
        child: ScaleTransition(
          scale: CurvedAnimation(
            parent: widget.animation,
            curve: Curves.easeOutBack,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 340),
            child: Material(
              color: Colors.transparent,
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 24),
                padding: const EdgeInsets.fromLTRB(22, 28, 22, 20),
                decoration: BoxDecoration(
                  color: AppDesignTokens.appWhite,
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(
                    color: AppDesignTokens.brandGreen.withValues(alpha: 0.45),
                  ),
                  boxShadow: AppDesignTokens.toyCardShadow,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      '✦ 勋章点亮 ✦',
                      style: TextStyle(
                        color: AppDesignTokens.brandGreen,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.2,
                      ),
                    ),
                    const SizedBox(height: 18),
                    AnimatedBuilder(
                      animation: _pulse,
                      builder: (BuildContext context, Widget? child) {
                        final double glow = 0.35 + (_pulse.value * 0.35);
                        return Container(
                          width: 128,
                          height: 128,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: RadialGradient(
                              colors: <Color>[
                                AppDesignTokens.brandGreen
                                    .withValues(alpha: 0.95),
                                AppDesignTokens.selectedSurface,
                              ],
                            ),
                            boxShadow: <BoxShadow>[
                              BoxShadow(
                                color: AppDesignTokens.brandGreen
                                    .withValues(alpha: glow),
                                blurRadius: 28 + (_pulse.value * 18),
                                spreadRadius: 2,
                              ),
                            ],
                          ),
                          child: child,
                        );
                      },
                      child: Icon(
                        badge.icon,
                        size: 56,
                        color: AppDesignTokens.onAccent,
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 28,
                      child: CustomPaint(
                        painter: _SparkPainter(progress: _pulse),
                        size: const Size(220, 28),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      badge.title,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: AppDesignTokens.textPrimary,
                        fontSize: 24,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${badge.description}已点亮',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: AppDesignTokens.textSecondary,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 22),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: AppDesignTokens.brandGreen,
                          foregroundColor: AppDesignTokens.onAccent,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        onPressed: widget.onContinue,
                        child: const Text('继续学习'),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: widget.onOpenWall,
                      child: Text(
                        '查看勋章墙',
                        style: TextStyle(
                          color: AppDesignTokens.textSecondary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SparkPainter extends CustomPainter {
  _SparkPainter({required this.progress}) : super(repaint: progress);

  final Animation<double> progress;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()..color = AppDesignTokens.brandGreen;
    final double t = progress.value;
    for (int i = 0; i < 8; i++) {
      final double x = size.width * ((i + 0.5) / 8);
      final double y =
          size.height * (0.35 + 0.35 * math.sin((t * math.pi * 2) + i));
      canvas.drawCircle(Offset(x, y), 1.6 + (i.isEven ? 0.8 : 0), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _SparkPainter oldDelegate) => true;
}
