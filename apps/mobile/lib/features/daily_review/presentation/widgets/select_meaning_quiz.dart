import 'package:flutter/material.dart';

import '../../../shared/presentation/pad/app_design_tokens.dart';
import '../../../words/presentation/widgets/atlas/atlas_illustration_card.dart';
import '../../../words/presentation/widgets/phonics_syllable_blocks.dart';

/// Pencil「选 · 释义四选一」panel: word hero, illustration toggle, 斩, A–D choices.
class SelectMeaningQuiz extends StatelessWidget {
  const SelectMeaningQuiz({
    required this.word,
    required this.ipa,
    required this.meaning,
    required this.options,
    required this.round,
    required this.totalRounds,
    required this.index,
    required this.total,
    required this.showIllustration,
    required this.imageUrl,
    required this.wrongHint,
    required this.pickedWrong,
    required this.onToggleIllustration,
    required this.onSpeakUk,
    required this.onSpeakUs,
    required this.onPick,
    required this.onSlash,
    required this.onRetryHint,
    super.key,
  });

  final String word;
  final String ipa;
  final String meaning;
  final List<String> options;
  final int round;
  final int totalRounds;
  final int index;
  final int total;
  final bool showIllustration;
  final String imageUrl;
  final String? wrongHint;
  final String? pickedWrong;
  final ValueChanged<bool> onToggleIllustration;
  final VoidCallback onSpeakUk;
  final VoidCallback onSpeakUs;
  final ValueChanged<String> onPick;
  final VoidCallback onSlash;
  final VoidCallback onRetryHint;

  static const List<String> _letters = <String>['A', 'B', 'C', 'D'];

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _WordHero(
          word: word,
          ipa: ipa,
          onSpeakUk: onSpeakUk,
          onSpeakUs: onSpeakUs,
        ),
        const SizedBox(height: 12),
        _Toolbar(
          roundLabel: '第 ${round + 1} / $totalRounds 轮',
          showIllustration: showIllustration,
          onToggleIllustration: onToggleIllustration,
          onSlash: onSlash,
        ),
        if (!showIllustration) ...<Widget>[
          const SizedBox(height: 8),
          Text(
            '插画已关闭，专心做题',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppDesignTokens.textSecondary,
            ),
          ),
        ],
        if (showIllustration) ...<Widget>[
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Stack(
              children: <Widget>[
                AtlasIllustrationCard(
                  word: word,
                  imageUrl: imageUrl,
                  gloss: '',
                  ipa: '',
                  showWord: false,
                  showScenarioChrome: true,
                  height: 168,
                ),
                Positioned(
                  left: 10,
                  top: 10,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Text(
                      '情景插画',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 14),
        Text(
          '选出最贴近的中文释义',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w800,
            color: AppDesignTokens.textPrimary,
          ),
        ),
        const SizedBox(height: 10),
        if (meaning.isEmpty)
          Text(
            '正在查找释义…',
            style: TextStyle(color: AppDesignTokens.textSecondary),
          )
        else
          for (int i = 0; i < options.length && i < 4; i++) ...<Widget>[
            if (i > 0) const SizedBox(height: 8),
            _ChoiceTile(
              letter: _letters[i],
              label: options[i],
              wrong: pickedWrong == options[i],
              onTap: () => onPick(options[i]),
            ),
          ],
        if (wrongHint != null && wrongHint!.isNotEmpty) ...<Widget>[
          const SizedBox(height: 12),
          Material(
            color: AppDesignTokens.dangerSoft,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: onRetryHint,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                child: Text(
                  wrongHint!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppDesignTokens.dangerText,
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                  ),
                ),
              ),
            ),
          ),
        ],
        const SizedBox(height: 16),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: AppDesignTokens.softGray,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            '选对进入下一词 · 「斩」= 已熟悉，跳过拼/句/扩',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: AppDesignTokens.textSecondary,
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '${index + 1} / $total',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: AppDesignTokens.textSecondary,
          ),
        ),
      ],
    );
  }
}

class _WordHero extends StatelessWidget {
  const _WordHero({
    required this.word,
    required this.ipa,
    required this.onSpeakUk,
    required this.onSpeakUs,
  });

  final String word;
  final String ipa;
  final VoidCallback onSpeakUk;
  final VoidCallback onSpeakUs;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppDesignTokens.borderGray),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          ColoredVowelHeadword(word: word, enableSyllableToggle: true),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  ipa.trim().isEmpty ? '· · ·' : ipa.trim(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppDesignTokens.textSecondary,
                  ),
                ),
              ),
              _LocaleChip(label: '英', onTap: onSpeakUk),
              const SizedBox(width: 6),
              _LocaleChip(label: '美', onTap: onSpeakUs),
            ],
          ),
        ],
      ),
    );
  }
}

class _LocaleChip extends StatelessWidget {
  const _LocaleChip({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppDesignTokens.softGray,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: AppDesignTokens.primaryBlue,
            ),
          ),
        ),
      ),
    );
  }
}

class _Toolbar extends StatelessWidget {
  const _Toolbar({
    required this.roundLabel,
    required this.showIllustration,
    required this.onToggleIllustration,
    required this.onSlash,
  });

  final String roundLabel;
  final bool showIllustration;
  final ValueChanged<bool> onToggleIllustration;
  final VoidCallback onSlash;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: AppDesignTokens.softGray,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            roundLabel,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: AppDesignTokens.textSecondary,
            ),
          ),
        ),
        const Spacer(),
        Text(
          '插画',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: AppDesignTokens.textSecondary,
          ),
        ),
        const SizedBox(width: 6),
        Switch.adaptive(
          value: showIllustration,
          activeThumbColor: AppDesignTokens.onAccent,
          activeTrackColor: AppDesignTokens.brandGreen,
          onChanged: onToggleIllustration,
        ),
        const SizedBox(width: 4),
        Material(
          color: AppDesignTokens.dangerSoft,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onSlash,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Text(
                '斩',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w900,
                  color: AppDesignTokens.dangerText,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ChoiceTile extends StatelessWidget {
  const _ChoiceTile({
    required this.letter,
    required this.label,
    required this.wrong,
    required this.onTap,
  });

  final String letter;
  final String label;
  final bool wrong;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Color bg = wrong
        ? AppDesignTokens.dangerSoft
        : AppDesignTokens.appWhite;
    final Color ring = wrong
        ? AppDesignTokens.dangerText
        : AppDesignTokens.borderGray;
    final Color badgeBg = wrong
        ? const Color(0xFF5C3030)
        : AppDesignTokens.softGray;
    final Color badgeFg = wrong
        ? AppDesignTokens.dangerText
        : AppDesignTokens.textSecondary;

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 14, 14, 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: ring, width: wrong ? 2 : 1),
          ),
          child: Row(
            children: <Widget>[
              Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: badgeBg,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  letter,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w900,
                    color: badgeFg,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 15,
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
