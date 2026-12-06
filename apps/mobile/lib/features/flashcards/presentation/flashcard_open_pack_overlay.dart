import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../vocab/presentation/vocab_theme.dart';
import 'flashcard_rarity_badge.dart';

/// Lightweight open-pack beat: foil pack → word chips fan → rarity badge.
///
/// Designed to run while the create API is in flight or right after success.
Future<void> playFlashcardOpenPack({
  required BuildContext context,
  required List<String> lemmas,
  required String rarity,
}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.black.withValues(alpha: 0.72),
    transitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (BuildContext ctx, Animation<double> a, Animation<double> b) {
      return _OpenPackStage(lemmas: lemmas, rarity: rarity);
    },
  );
}

class _OpenPackStage extends StatefulWidget {
  const _OpenPackStage({required this.lemmas, required this.rarity});

  final List<String> lemmas;
  final String rarity;

  @override
  State<_OpenPackStage> createState() => _OpenPackStageState();
}

class _OpenPackStageState extends State<_OpenPackStage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  );

  @override
  void initState() {
    super.initState();
    _ctrl.forward().whenComplete(() {
      if (mounted) Navigator.of(context).pop();
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final List<String> words = widget.lemmas.take(5).toList();
    return Material(
      color: Colors.transparent,
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (BuildContext context, Widget? _) {
          final double t = Curves.easeOutCubic.transform(_ctrl.value);
          final double packScale = 1.0 - 0.35 * Curves.easeIn.transform(
            ((_ctrl.value - 0.35) / 0.4).clamp(0.0, 1.0),
          );
          final double packOpacity = (1.0 - ((_ctrl.value - 0.45) / 0.35))
              .clamp(0.0, 1.0);
          final double badgeT = ((_ctrl.value - 0.55) / 0.35).clamp(0.0, 1.0);
          return Stack(
            alignment: Alignment.center,
            children: <Widget>[
              Opacity(
                opacity: packOpacity,
                child: Transform.scale(
                  scale: packScale,
                  child: _FoilPack(progress: t),
                ),
              ),
              for (int i = 0; i < words.length; i += 1)
                _FlyingChip(
                  lemma: words[i],
                  index: i,
                  total: words.length,
                  t: ((_ctrl.value - 0.18) / 0.55).clamp(0.0, 1.0),
                ),
              Opacity(
                opacity: Curves.easeOut.transform(badgeT),
                child: Transform.scale(
                  scale: 0.6 + 0.4 * Curves.elasticOut.transform(badgeT),
                  child: FlashcardRarityBadge(rarity: widget.rarity),
                ),
              ),
              Positioned(
                bottom: 120,
                child: Text(
                  _ctrl.value < 0.5 ? '开包中…' : '场景卡就绪',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    // Always light: dialog sits on a dark barrier in both themes.
                    color: AppDesignTokens.onAccent,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _FoilPack extends StatelessWidget {
  const _FoilPack({required this.progress});

  final double progress;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 168,
      height: 220,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            const Color(0xFF12141A),
            VocabTheme.card,
            const Color(0xFF2A2E38),
          ],
        ),
        border: Border.all(
          color: AppDesignTokens.navAccent.withValues(alpha: 0.55),
          width: 1.4,
        ),
        boxShadow: AppDesignTokens.toyCardShadow,
      ),
      child: Stack(
        children: <Widget>[
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 36 + 20 * progress,
            child: Container(
              decoration: BoxDecoration(
                color: const Color(0xFF2A2E38),
                borderRadius: BorderRadius.vertical(
                  top: const Radius.circular(18),
                  bottom: Radius.circular(8 * progress),
                ),
              ),
            ),
          ),
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  '今日词袋',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                    color: VocabTheme.textPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '撕开 → 场景卡',
                  style: TextStyle(
                    fontSize: 11,
                    color: VocabTheme.textMuted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FlyingChip extends StatelessWidget {
  const _FlyingChip({
    required this.lemma,
    required this.index,
    required this.total,
    required this.t,
  });

  final String lemma;
  final int index;
  final int total;
  final double t;

  @override
  Widget build(BuildContext context) {
    final double angle = -0.9 + (1.8 * index / math.max(1, total - 1));
    final double dist = 110 * Curves.easeOutBack.transform(t);
    final Offset offset = Offset(
      math.sin(angle) * dist,
      -40 - math.cos(angle) * dist * 0.55,
    );
    return Transform.translate(
      offset: offset,
      child: Opacity(
        opacity: Curves.easeOut.transform(t),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: VocabTheme.card,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: VocabTheme.border),
          ),
          child: Text(
            lemma,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: VocabTheme.textPrimary,
            ),
          ),
        ),
      ),
    );
  }
}
