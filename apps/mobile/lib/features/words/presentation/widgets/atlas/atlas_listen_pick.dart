import 'package:flutter/material.dart';

import '../../../../shared/presentation/pad/app_design_tokens.dart';

/// 听音辨词 — play audio, pick the headword from options (Word Atlas style).
class AtlasListenPick extends StatefulWidget {
  const AtlasListenPick({
    required this.target,
    required this.options,
    required this.onCorrect,
    required this.onWrong,
    this.onPlay,
    this.playing = false,
    super.key,
  });

  final String target;
  final List<String> options;
  final VoidCallback onCorrect;
  final VoidCallback onWrong;
  final VoidCallback? onPlay;
  final bool playing;

  @override
  State<AtlasListenPick> createState() => _AtlasListenPickState();
}

class _AtlasListenPickState extends State<AtlasListenPick> {
  String? _picked;
  bool _locked = false;

  @override
  void didUpdateWidget(covariant AtlasListenPick oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.target != widget.target) {
      _picked = null;
      _locked = false;
    }
  }

  void _choose(String option) {
    if (_locked) return;
    final bool ok =
        option.trim().toLowerCase() == widget.target.trim().toLowerCase();
    setState(() {
      _picked = option;
      _locked = true;
    });
    if (ok) {
      widget.onCorrect();
    } else {
      widget.onWrong();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          '听，是哪个词？',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color: AppDesignTokens.textPrimary,
          ),
        ),
        const SizedBox(height: 16),
        Center(
          child: Material(
            color: AppDesignTokens.primaryBlue.withValues(alpha: 0.18),
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: widget.playing ? null : widget.onPlay,
              child: SizedBox(
                width: 88,
                height: 88,
                child: Icon(
                  widget.playing
                      ? Icons.graphic_eq_rounded
                      : Icons.hearing_rounded,
                  size: 36,
                  color: AppDesignTokens.primaryBlue,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '点圆钮重听',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: AppDesignTokens.textSecondary),
        ),
        const SizedBox(height: 18),
        for (final String option in widget.options) ...<Widget>[
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: OutlinedButton(
              onPressed: _locked ? null : () => _choose(option),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppDesignTokens.textPrimary,
                side: BorderSide(
                  color: _borderFor(option),
                  width: _picked == option ? 2 : 1,
                ),
                backgroundColor: _bgFor(option),
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              child: Text(
                option,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Color _borderFor(String option) {
    if (_picked == null) return AppDesignTokens.borderGray;
    final bool isTarget =
        option.toLowerCase() == widget.target.toLowerCase();
    if (option == _picked) {
      return isTarget ? AppDesignTokens.brandGreen : const Color(0xFFE85D5D);
    }
    if (isTarget && _locked) return AppDesignTokens.brandGreen;
    return AppDesignTokens.borderGray;
  }

  Color _bgFor(String option) {
    if (_picked == null) return Colors.transparent;
    final bool isTarget =
        option.toLowerCase() == widget.target.toLowerCase();
    if (option == _picked) {
      return isTarget
          ? AppDesignTokens.selectedSurface
          : const Color(0x33E85D5D);
    }
    return Colors.transparent;
  }
}
