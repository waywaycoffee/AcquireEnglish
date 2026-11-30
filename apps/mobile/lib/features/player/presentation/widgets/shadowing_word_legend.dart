import 'package:flutter/material.dart';

import '../../../shared/presentation/pad/app_design_tokens.dart';
import '../../domain/pronunciation_assessment.dart';

/// MatchTag → UI: 正确 / 读错 / 漏读 / 增读 (SOE tags, learner-facing colors).
Color shadowingMatchColor(PronunciationWordResult word) {
  switch (word.matchTag) {
    case 1:
      return AppDesignTokens.dangerText;
    case 2:
      return AppDesignTokens.textSecondary;
    case 3:
      return AppDesignTokens.orange;
    case 4:
      return AppDesignTokens.textSecondary;
    default:
      if (word.accuracy != null && word.accuracy! < 60) {
        return AppDesignTokens.orange;
      }
      return AppDesignTokens.brandGreen;
  }
}

Color shadowingMatchChipFill(PronunciationWordResult word) {
  final Color base = shadowingMatchColor(word);
  if (word.matchTag == 2 || word.matchTag == 4) {
    return AppDesignTokens.softGray;
  }
  if (word.matchTag == 1) {
    return AppDesignTokens.dangerSoft;
  }
  if (word.matchTag == 3) {
    return AppDesignTokens.isDark
        ? const Color(0xFF3D3220)
        : const Color(0xFFFFF3E0);
  }
  return AppDesignTokens.successSoft;
}

String shadowingMatchLabel(PronunciationWordResult word) {
  final String tip = word.shadowingFeedback;
  if (tip.isNotEmpty) return tip;
  return '正确';
}

/// Compact four-color legend under shadowing scores.
class ShadowingWordLegend extends StatelessWidget {
  const ShadowingWordLegend({super.key});

  static List<(Color, String)> get items => <(Color, String)>[
    (AppDesignTokens.brandGreen, '正确'),
    (AppDesignTokens.orange, '读错'),
    (AppDesignTokens.textSecondary, '漏读'),
    (AppDesignTokens.dangerText, '增读'),
  ];

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 10,
      runSpacing: 4,
      children: <Widget>[
        for (final (Color c, String label) in items)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: c, shape: BoxShape.circle),
              ),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  color: AppDesignTokens.textSecondary,
                ),
              ),
            ],
          ),
      ],
    );
  }
}

class ShadowingWordChips extends StatelessWidget {
  const ShadowingWordChips({required this.words, super.key});

  final List<PronunciationWordResult> words;

  @override
  Widget build(BuildContext context) {
    if (words.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: <Widget>[
            for (final PronunciationWordResult word in words)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: shadowingMatchChipFill(word),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  (word.referenceWord.isNotEmpty
                          ? word.referenceWord
                          : word.word)
                      .toLowerCase(),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppDesignTokens.textPrimary,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        const ShadowingWordLegend(),
      ],
    );
  }
}

/// Preserves the original sentence and styles only the words needing attention.
class ShadowingMarkedSentence extends StatelessWidget {
  const ShadowingMarkedSentence({
    required this.reference,
    required this.errors,
    super.key,
  });

  final String reference;
  final Map<int, int> errors;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text.rich(TextSpan(children: _spans(reference))),
        if (errors.containsValue(3)) Text('读错：${_wordsWithTag(3).join('、')}'),
        if (errors.containsValue(2)) Text('漏读：${_wordsWithTag(2).join('、')}'),
      ],
    );
  }

  static final _pattern = RegExp(r"[A-Za-z0-9]+(?:['’][A-Za-z0-9]+)?");

  List<String> _wordsWithTag(int tag) {
    final words = _pattern.allMatches(reference).toList();
    return [
      for (var i = 0; i < words.length; i++)
        if (errors[i] == tag) words[i][0]!,
    ];
  }

  List<TextSpan> _spans(String text) {
    final spans = <TextSpan>[];
    var index = 0;
    var end = 0;
    for (final match in _pattern.allMatches(text)) {
      spans.add(TextSpan(text: text.substring(end, match.start)));
      final tag = errors[index++];
      spans.add(
        TextSpan(
          text: match[0],
          style: tag == null
              ? null
              : TextStyle(
                  color: tag == 2
                      ? const Color(0xFFD08700)
                      : const Color(0xFFE53935),
                  fontWeight: FontWeight.bold,
                  decoration: tag == 2
                      ? TextDecoration.lineThrough
                      : TextDecoration.underline,
                ),
        ),
      );
      end = match.end;
    }
    spans.add(TextSpan(text: text.substring(end)));
    return spans;
  }
}
