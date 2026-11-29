import 'package:flutter/material.dart';

import '../../../../shared/presentation/pad/app_design_tokens.dart';
import 'atlas_illustration_card.dart';

/// 看图补句 — illustration + cloze sentence, pick the missing word.
class AtlasPictureCloze extends StatefulWidget {
  const AtlasPictureCloze({
    required this.word,
    required this.imageUrl,
    required this.sentence,
    required this.options,
    required this.onCorrect,
    required this.onWrong,
    this.sentenceZh = '',
    super.key,
  });

  final String word;
  final String imageUrl;
  final String sentence;
  final String sentenceZh;
  final List<String> options;
  final VoidCallback onCorrect;
  final VoidCallback onWrong;

  static String clozeSentence(String sentence, String word) {
    final String trimmed = sentence.trim();
    if (trimmed.isEmpty || word.trim().isEmpty) return '___';
    final RegExp re = RegExp(
      '\\b${RegExp.escape(word.trim())}\\b',
      caseSensitive: false,
    );
    if (re.hasMatch(trimmed)) {
      return trimmed.replaceFirst(re, '______');
    }
    return trimmed;
  }

  @override
  State<AtlasPictureCloze> createState() => _AtlasPictureClozeState();
}

class _AtlasPictureClozeState extends State<AtlasPictureCloze> {
  String? _picked;
  bool _locked = false;

  @override
  void didUpdateWidget(covariant AtlasPictureCloze oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.word != widget.word) {
      _picked = null;
      _locked = false;
    }
  }

  void _choose(String option) {
    if (_locked) return;
    final bool ok =
        option.trim().toLowerCase() == widget.word.trim().toLowerCase();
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
    final String cloze = AtlasPictureCloze.clozeSentence(
      widget.sentence,
      widget.word,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          '看图，补全这句话',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color: AppDesignTokens.textPrimary,
          ),
        ),
        const SizedBox(height: 12),
        AtlasIllustrationCard(
          word: widget.word,
          imageUrl: widget.imageUrl,
          showWord: false,
          height: 180,
        ),
        const SizedBox(height: 14),
        Text(
          cloze,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 17,
            height: 1.45,
            fontWeight: FontWeight.w600,
            color: AppDesignTokens.textPrimary,
          ),
        ),
        if (_locked && widget.sentenceZh.isNotEmpty) ...<Widget>[
          const SizedBox(height: 8),
          Text(
            widget.sentenceZh,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              color: AppDesignTokens.textSecondary,
            ),
          ),
        ],
        const SizedBox(height: 16),
        for (final String option in widget.options) ...<Widget>[
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: OutlinedButton(
              onPressed: _locked ? null : () => _choose(option),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppDesignTokens.textPrimary,
                side: BorderSide(
                  color: () {
                    if (_picked == null) return AppDesignTokens.borderGray;
                    final bool isTarget =
                        option.toLowerCase() == widget.word.toLowerCase();
                    if (option == _picked) {
                      return isTarget
                          ? AppDesignTokens.brandGreen
                          : const Color(0xFFE85D5D);
                    }
                    if (isTarget && _locked) {
                      return AppDesignTokens.brandGreen;
                    }
                    return AppDesignTokens.borderGray;
                  }(),
                  width: _picked == option ? 2 : 1,
                ),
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
}
