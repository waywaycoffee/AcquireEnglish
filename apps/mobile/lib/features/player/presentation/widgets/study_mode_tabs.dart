import 'package:flutter/material.dart';

import 'study_shell_tokens.dart';

enum StudyModeTab {
  subtitles,
  shadowing,
  coach,
  dictation,
  practice,
  wordCards,
}

extension StudyModeTabLabel on StudyModeTab {
  String get label {
    switch (this) {
      case StudyModeTab.subtitles:
        return '字幕';
      case StudyModeTab.shadowing:
        return '跟读';
      case StudyModeTab.coach:
        return '数字人';
      case StudyModeTab.dictation:
        return '听写';
      case StudyModeTab.practice:
        return '练习';
      case StudyModeTab.wordCards:
        return '背单词';
    }
  }
}

/// Full mode strip — kept for tests / rare embeds. Live player uses
/// [StudyModeActiveHeader] so subtitle tools are not duplicated as top tabs.
class StudyModeTabs extends StatelessWidget {
  const StudyModeTabs({
    required this.value,
    required this.onChanged,
    super.key,
  });

  final StudyModeTab value;
  final ValueChanged<StudyModeTab> onChanged;

  @override
  Widget build(BuildContext context) {
    final StudyShellColors colors = StudyShellColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.chipIdle,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: colors.border.withValues(alpha: 0.65)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Row(
            children: StudyModeTab.values.map((StudyModeTab tab) {
              final bool selected = tab == value;
              return Expanded(
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    key: ValueKey<String>('study-tab-${tab.name}'),
                    borderRadius: BorderRadius.circular(999),
                    onTap: () => onChanged(tab),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: selected ? colors.accent : Colors.transparent,
                        borderRadius: BorderRadius.circular(999),
                        boxShadow: selected
                            ? <BoxShadow>[
                                BoxShadow(
                                  color: colors.playGlow,
                                  blurRadius: 12,
                                  offset: const Offset(0, 2),
                                ),
                              ]
                            : null,
                      ),
                      child: Text(
                        tab.label,
                        style: TextStyle(
                          fontSize: StudyModeTab.values.length > 4 ? 12.5 : 14,
                          fontWeight: FontWeight.w700,
                          color: selected
                              ? colors.accentOn
                              : colors.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }).toList(growable: false),
          ),
        ),
      ),
    );
  }
}

/// Shown only when a non-subtitle study mode is open. Subtitle list already
/// carries 听写 / 练习 / 跟读 entry points — no parallel top tab strip.
class StudyModeActiveHeader extends StatelessWidget {
  const StudyModeActiveHeader({
    required this.value,
    required this.onBackToSubtitles,
    super.key,
  });

  final StudyModeTab value;
  final VoidCallback onBackToSubtitles;

  @override
  Widget build(BuildContext context) {
    if (value == StudyModeTab.subtitles) {
      return const SizedBox.shrink();
    }
    final StudyShellColors colors = StudyShellColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
      child: Row(
        children: <Widget>[
          Material(
            color: colors.chipIdle,
            borderRadius: BorderRadius.circular(999),
            child: InkWell(
              key: const Key('study-mode-back-subtitles'),
              borderRadius: BorderRadius.circular(999),
              onTap: onBackToSubtitles,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(
                      Icons.chevron_left_rounded,
                      size: 18,
                      color: colors.textSecondary,
                    ),
                    const SizedBox(width: 2),
                    Text(
                      '字幕',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              value.label,
              key: ValueKey<String>('study-mode-active-${value.name}'),
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: colors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
