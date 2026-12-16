import '../../../shared/presentation/learning_palette.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../../config/theme/theme_logic.dart';
import '../../../shared/presentation/pad/app_design_tokens.dart';

class ThemeWidget extends ConsumerWidget {
  const ThemeWidget({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeMode mode = ref.watch(themeLogicProvider).themeMode;
    final ThemeMode selected = mode;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          '界面主题',
          style: TextStyle(
            fontWeight: FontWeight.w800,
            color: AppDesignTokens.textPrimary,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '选择浅色、深色或跟随系统',
          style: TextStyle(
            fontSize: 13,
            color: AppDesignTokens.textSecondary,
          ),
        ),
        const SizedBox(height: 12),
        SegmentedButton<ThemeMode>(
          showSelectedIcon: false,
          style: ButtonStyle(
            foregroundColor: WidgetStateProperty.resolveWith<Color>((
              Set<WidgetState> states,
            ) {
              if (states.contains(WidgetState.selected)) {
                return AppDesignTokens.textPrimary;
              }
              return AppDesignTokens.textSecondary;
            }),
            backgroundColor: WidgetStateProperty.resolveWith<Color>((
              Set<WidgetState> states,
            ) {
              if (states.contains(WidgetState.selected)) {
                return LearningPalette.soft;
              }
              return Colors.transparent;
            }),
          ),
          selected: <ThemeMode>{selected},
          segments: const <ButtonSegment<ThemeMode>>[
            ButtonSegment<ThemeMode>(
              value: ThemeMode.dark,
              icon: Icon(Icons.dark_mode_rounded, size: 18),
              label: Text('深色'),
            ),
            ButtonSegment<ThemeMode>(
              value: ThemeMode.light,
              icon: Icon(Icons.light_mode_rounded, size: 18),
              label: Text('浅色'),
            ),
            ButtonSegment<ThemeMode>(value:ThemeMode.system,label:Text('系统')),
          ],
          onSelectionChanged: (Set<ThemeMode> next) {
            ref.read(themeLogicProvider.notifier).setThemeMode(next.first);
          },
        ),
      ],
    );
  }
}
