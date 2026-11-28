import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/presentation/pad/app_design_tokens.dart';
import '../domain/coach_explain_style.dart';
import 'coach_explain_style_provider.dart';

/// User choice: Chinese teacher or English-only coach.
class CoachExplainStyleSwitch extends ConsumerWidget {
  const CoachExplainStyleSwitch({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final CoachExplainStyle style = ref.watch(coachExplainStyleProvider);
    final Color ink = AppDesignTokens.textPrimary;
    return SegmentedButton<CoachExplainStyle>(
      showSelectedIcon: false,
      style: ButtonStyle(
        visualDensity: VisualDensity.compact,
        foregroundColor: WidgetStatePropertyAll<Color>(ink),
        backgroundColor: WidgetStateProperty.resolveWith((Set<WidgetState> states) {
          if (states.contains(WidgetState.selected)) {
            return AppDesignTokens.selectedSurface;
          }
          return AppDesignTokens.softWhite;
        }),
      ),
      segments: const <ButtonSegment<CoachExplainStyle>>[
        ButtonSegment<CoachExplainStyle>(
          value: CoachExplainStyle.zhTeacher,
          label: Text('中文老师'),
          tooltip: '中文讲解，英文跟读',
        ),
        ButtonSegment<CoachExplainStyle>(
          value: CoachExplainStyle.enTeacher,
          label: Text('外教'),
          tooltip: '全程英文讲解',
        ),
      ],
      selected: <CoachExplainStyle>{style},
      onSelectionChanged: (Set<CoachExplainStyle> next) {
        if (next.isEmpty) return;
        ref.read(coachExplainStyleProvider.notifier).setStyle(next.first);
      },
    );
  }
}
