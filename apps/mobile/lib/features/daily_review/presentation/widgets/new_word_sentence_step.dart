import 'package:flutter/material.dart';

import '../../../shared/presentation/pad/app_design_tokens.dart';
import '../../../words/presentation/widgets/atlas/atlas_illustration_card.dart';

/// Build 4 cloze options: the lemma plus plausible same-family foils.
///
/// Mirrors design `04_sentence_cloze` (motivates / motivated / motivation / …).
List<String> buildClozeOptions(
  String lemma, {
  Iterable<String> pool = const <String>[],
  int seed = 0,
}) {
  final String w = lemma.trim();
  if (w.isEmpty) return const <String>[];
  final String lower = w.toLowerCase();
  final List<String> foils = <String>[];
  void add(String value) {
    final String v = value.trim();
    if (v.isEmpty || v.toLowerCase() == lower) return;
    if (!foils.any((String f) => f.toLowerCase() == v.toLowerCase())) {
      foils.add(v);
    }
  }

  final bool endsE = lower.endsWith('e');
  final bool endsY =
      lower.endsWith('y') && lower.length > 2 && !'aeiou'.contains(lower[lower.length - 2]);
  add(endsY ? '${w.substring(0, w.length - 1)}ies' : '${w}s');
  add(endsE ? '${w}d' : (endsY ? '${w.substring(0, w.length - 1)}ied' : '${w}ed'));
  add(endsE ? '${w.substring(0, w.length - 1)}ing' : '${w}ing');
  add(endsE ? '${w}r' : '${w}er');
  add('${w}ly');
  for (final String other in pool) {
    if (foils.length >= 8) break;
    add(other);
  }
  final List<String> picked = foils.take(3).toList();
  final List<String> out = <String>[w, ...picked];
  // Deterministic shuffle so options do not jump on rebuild.
  final int n = out.length;
  for (int i = n - 1; i > 0; i--) {
    final int j = (seed * 31 + i * 17 + lower.codeUnitAt(0)) % (i + 1);
    final String tmp = out[i];
    out[i] = out[j];
    out[j] = tmp;
  }
  return out;
}

/// 句 · 例句填空 (design `04_sentence_cloze`).
class NewWordSentenceStep extends StatefulWidget {
  const NewWordSentenceStep({
    required this.word,
    required this.imageUrl,
    required this.sentenceEn,
    required this.sentenceZh,
    required this.targetPattern,
    required this.options,
    required this.filled,
    required this.wrongPick,
    required this.sentenceIndex,
    required this.sentenceCount,
    required this.onConfirm,
    required this.onSpeak,
    required this.onShadow,
    required this.onContinue,
    required this.onSkip,
    this.score,
    this.sourceLabel = '',
    super.key,
  });

  final String word;
  final String imageUrl;
  final String sentenceEn;
  final String sentenceZh;
  final RegExp targetPattern;
  final List<String> options;
  final bool filled;
  final String? wrongPick;
  final int sentenceIndex;
  final int sentenceCount;
  final ValueChanged<String> onConfirm;
  final VoidCallback onSpeak;
  final VoidCallback onShadow;
  final VoidCallback onContinue;
  final VoidCallback onSkip;
  final int? score;
  final String sourceLabel;

  @override
  State<NewWordSentenceStep> createState() => _NewWordSentenceStepState();
}

class _NewWordSentenceStepState extends State<NewWordSentenceStep> {
  static const List<String> _letters = <String>['A', 'B', 'C', 'D'];
  String? _selected;

  @override
  void didUpdateWidget(covariant NewWordSentenceStep oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sentenceIndex != widget.sentenceIndex ||
        oldWidget.word != widget.word) {
      _selected = null;
    }
  }

  List<InlineSpan> _sentenceSpans() {
    final TextStyle base = TextStyle(
      fontSize: 22,
      fontWeight: FontWeight.w900,
      height: 1.4,
      color: AppDesignTokens.textPrimary,
    );
    final Match? m = widget.targetPattern.firstMatch(widget.sentenceEn);
    if (m == null) {
      return <InlineSpan>[TextSpan(text: widget.sentenceEn, style: base)];
    }
    final String before = widget.sentenceEn.substring(0, m.start);
    final String after = widget.sentenceEn.substring(m.end);
    final String shown = _selected ?? '';
    return <InlineSpan>[
      TextSpan(text: before, style: base),
      WidgetSpan(
        alignment: PlaceholderAlignment.middle,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 4),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(
            color: widget.filled
                ? AppDesignTokens.successSoft
                : AppDesignTokens.softWhite,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: AppDesignTokens.brandGreen,
              width: widget.filled ? 2 : 1.2,
            ),
          ),
          child: Text(
            widget.filled
                ? m.group(0)!
                : (shown.isEmpty ? '_ _ _ _ _' : shown),
            style: base.copyWith(
              fontSize: 20,
              color: widget.filled || shown.isNotEmpty
                  ? AppDesignTokens.brandGreen
                  : AppDesignTokens.textSecondary,
            ),
          ),
        ),
      ),
      TextSpan(text: after, style: base),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: AtlasIllustrationCard(
            word: widget.word,
            imageUrl: widget.imageUrl,
            gloss: '',
            showWord: false,
            showScenarioChrome: true,
            height: 150,
          ),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 14),
          decoration: BoxDecoration(
            color: AppDesignTokens.appWhite,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppDesignTokens.borderGray),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Text(
                    widget.sentenceCount > 1
                        ? '选词填入句子 · ${widget.sentenceIndex + 1}/${widget.sentenceCount}'
                        : '选词填入句子',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: AppDesignTokens.brandGreen,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: '听例句',
                    onPressed: widget.onSpeak,
                    icon: Icon(
                      Icons.volume_up_rounded,
                      color: AppDesignTokens.brandGreen,
                    ),
                  ),
                ],
              ),
              Text.rich(TextSpan(children: _sentenceSpans())),
              if (widget.sentenceZh.trim().isNotEmpty) ...<Widget>[
                const SizedBox(height: 8),
                Text(
                  widget.sentenceZh.trim(),
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.4,
                    color: AppDesignTokens.textSecondary,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 2.6,
          children: <Widget>[
            for (int i = 0; i < widget.options.length && i < 4; i++)
              _OptionTile(
                letter: _letters[i],
                label: widget.options[i],
                selected: _selected == widget.options[i],
                wrong: widget.wrongPick == widget.options[i],
                correct: widget.filled &&
                    widget.options[i].toLowerCase() ==
                        widget.word.toLowerCase(),
                enabled: !widget.filled,
                onTap: () => setState(() => _selected = widget.options[i]),
              ),
          ],
        ),
        const SizedBox(height: 12),
        _ShadowCard(score: widget.score, onShadow: widget.onShadow),
        const SizedBox(height: 14),
        if (!widget.filled)
          FilledButton(
            onPressed: _selected == null
                ? null
                : () => widget.onConfirm(_selected!),
            style: FilledButton.styleFrom(
              backgroundColor: AppDesignTokens.brandGreen,
              foregroundColor: AppDesignTokens.onAccent,
              padding: const EdgeInsets.symmetric(vertical: 16),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            child: const Text(
              '确认答案',
              style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16),
            ),
          )
        else
          FilledButton(
            onPressed: widget.onContinue,
            style: FilledButton.styleFrom(
              backgroundColor: AppDesignTokens.brandGreen,
              foregroundColor: AppDesignTokens.onAccent,
              padding: const EdgeInsets.symmetric(vertical: 16),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            child: Text(
              widget.sentenceIndex + 1 >= widget.sentenceCount
                  ? '下一步'
                  : '下一句',
              style:
                  const TextStyle(fontWeight: FontWeight.w900, fontSize: 16),
            ),
          ),
        TextButton(
          onPressed: widget.onSkip,
          child: Text(
            '跳过本句',
            style: TextStyle(color: AppDesignTokens.textSecondary),
          ),
        ),
      ],
    );
  }
}

class _OptionTile extends StatelessWidget {
  const _OptionTile({
    required this.letter,
    required this.label,
    required this.selected,
    required this.wrong,
    required this.correct,
    required this.enabled,
    required this.onTap,
  });

  final String letter;
  final String label;
  final bool selected;
  final bool wrong;
  final bool correct;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Color ring = wrong
        ? AppDesignTokens.dangerText
        : (selected || correct
            ? AppDesignTokens.brandGreen
            : AppDesignTokens.borderGray);
    final Color bg = wrong
        ? AppDesignTokens.dangerSoft
        : (selected || correct
            ? AppDesignTokens.successSoft
            : AppDesignTokens.appWhite);
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: enabled ? onTap : null,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: ring,
              width: selected || wrong || correct ? 2 : 1,
            ),
          ),
          child: Row(
            children: <Widget>[
              Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppDesignTokens.softGray,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  letter,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w900,
                    color: selected || correct
                        ? AppDesignTokens.brandGreen
                        : AppDesignTokens.textSecondary,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: AppDesignTokens.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ShadowCard extends StatelessWidget {
  const _ShadowCard({required this.score, required this.onShadow});

  final int? score;
  final VoidCallback onShadow;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(
        color: AppDesignTokens.successSoft,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: AppDesignTokens.brandGreen.withValues(alpha: 0.4),
        ),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '跟读整句',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                    color: AppDesignTokens.brandGreen,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  score == null ? '点击麦克风朗读，AI 评分（可选）' : '上次 $score 分',
                  style: TextStyle(
                    fontSize: 11,
                    color: AppDesignTokens.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          IconButton.filledTonal(
            onPressed: onShadow,
            icon: Icon(Icons.mic_rounded, color: AppDesignTokens.brandGreen),
          ),
        ],
      ),
    );
  }
}
