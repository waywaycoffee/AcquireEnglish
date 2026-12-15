import 'package:flutter/material.dart';

import '../../shared/presentation/pad/app_design_tokens.dart';

enum DoorTheme {
  speaking('growth-companion-daily.webp', 0xFFD6F4EF, 0xFF133D3B, 0xFF00776D),
  study('growth-companion-confident.webp', 0xFFDEEDFF, 0xFF20334D, 0xFF245F9A),
  play('word_guard/wg-pet-leafCat.png', 0xFFDDF2DF, 0xFF203B31, 0xFF33714A),
  growth('growth-companion.webp', 0xFFECE6FF, 0xFF352C50, 0xFF684CB1),
  reading('growth-level-4.webp', 0xFFECE6FF, 0xFF352C50, 0xFF684CB1);

  const DoorTheme(this.image, this.light, this.dark, this.accent);
  final String image;
  final int light;
  final int dark;
  final int accent;
}

/// One action for the whole surface, including the illustration.
class DoorHighlight extends StatelessWidget {
  const DoorHighlight({
    required this.theme,
    required this.title,
    required this.subtitle,
    required this.action,
    required this.onTap,
    super.key,
  });
  final DoorTheme theme;
  final String title;
  final String subtitle;
  final String action;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bool dark = AppDesignTokens.isDark;
    final Color accent = Color(theme.accent);
    final double height = switch (theme) {
      DoorTheme.play => 208,
      DoorTheme.speaking => 188,
      DoorTheme.growth => 164,
      _ => 144,
    };
    return Semantics(
      button: true,
      child: Material(
        color: Color(dark ? theme.dark : theme.light),
        borderRadius: BorderRadius.circular(22),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints box) {
              final bool showArt =
                  box.maxWidth >= 292 &&
                  MediaQuery.textScalerOf(context).scale(14) <= 19;
              return ConstrainedBox(
                constraints: BoxConstraints(minHeight: height),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              title,
                              style: TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w800,
                                color: AppDesignTokens.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              subtitle,
                              style: TextStyle(
                                fontSize: 13,
                                color: dark
                                    ? const Color(0xFFCEDAE7)
                                    : const Color(0xFF46566C),
                              ),
                            ),
                            const SizedBox(height: 12),
                            DecoratedBox(
                              decoration: BoxDecoration(
                                color: dark ? Colors.white : accent,
                                borderRadius: BorderRadius.circular(24),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 10,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: <Widget>[
                                    Flexible(
                                      child: Text(
                                        action,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 14,
                                          color: dark ? accent : Colors.white,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Icon(
                                      Icons.arrow_forward_rounded,
                                      size: 17,
                                      color: dark ? accent : Colors.white,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (showArt)
                        Image.asset(
                          'assets/img/${theme.image}',
                          width: (box.maxWidth * .36).clamp(94, 172),
                          height: height - 24,
                          fit: BoxFit.contain,
                          excludeFromSemantics: true,
                          cacheWidth: 420,
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
