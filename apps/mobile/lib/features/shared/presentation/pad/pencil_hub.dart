import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../word_guard/presentation/pet_companion.dart';

import '../media/cover_image.dart';
import 'arcade_hub_theme.dart';

typedef HubAction = ({String label, IconData icon, VoidCallback open});

HubAction hubLink(
  BuildContext context,
  String label,
  IconData icon,
  String route,
) => (label: label, icon: icon, open: () => context.push(route));

enum HubTint {
  teal(0xffd6f4ef, 0xff133d3b, 0xff007c73),
  green(0xffddf2df, 0xff203b31, 0xff286748),
  blue(0xffdeedff, 0xff20334d, 0xff245891),
  purple(0xffece6ff, 0xff352c50, 0xff6544a1);

  const HubTint(this.light, this.dark, this.ink);
  final int light;
  final int dark;
  final int ink;
}

class PencilHero extends ConsumerWidget {
  const PencilHero({
    required this.title,
    required this.subtitle,
    required this.action,
    required this.onPressed,
    required this.tint,
    required this.height,
    required this.petMotion,
    this.previewIcon,
    this.coverPath = '',
    super.key,
  });

  final String title, subtitle, action;
  final DoorPetMotion petMotion;
  final IconData? previewIcon;
  final String coverPath;
  final VoidCallback onPressed;
  final HubTint tint;
  final double height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool showPet = ref.watch(petCompanionEnabledProvider);
    final ArcadePalette palette = context.arcade;
    final Color accent = Color(tint.ink);
    final bool hasPreview = previewIcon != null;
    const double previewPetSize = 104;
    const double previewPetInset = 8;
    final Color plate = Color(palette.dark ? tint.dark : tint.light);
    final Widget copy = Padding(
      padding: const EdgeInsets.fromLTRB(18, 14, 12, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Text(
            title,
            style: TextStyle(
              color: hasPreview ? Colors.white : palette.snow,
              fontSize: 22,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: hasPreview ? const Color(0xfff1f4f8) : palette.mist,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 10),
          FilledButton(
            onPressed: onPressed,
            style: FilledButton.styleFrom(
              backgroundColor: palette.dark || hasPreview
                  ? Colors.white
                  : accent,
              foregroundColor: palette.dark || hasPreview
                  ? accent
                  : Colors.white,
            ),
            child: Text(action),
          ),
        ],
      ),
    );
    return Container(
      constraints: BoxConstraints(minHeight: height),
      decoration: BoxDecoration(
        color: plate,
        borderRadius: BorderRadius.circular(22),
      ),
      clipBehavior: Clip.antiAlias,
      child: hasPreview
          ? Stack(
              children: <Widget>[
                Positioned.fill(
                  child: IgnorePointer(
                    child: ExcludeSemantics(
                      child: _PreviewCover(
                        path: coverPath,
                        icon: previewIcon!,
                        accent: accent,
                      ),
                    ),
                  ),
                ),
                const Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: <Color>[
                          Color(0xf0121925),
                          Color(0xcf121925),
                          Color(0x24121925),
                        ],
                        stops: <double>[0, .57, 1],
                      ),
                    ),
                  ),
                ),
                ConstrainedBox(
                  constraints: BoxConstraints(minHeight: height),
                  child: Align(
                    widthFactor: 1,
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: EdgeInsets.only(
                        right: showPet ? previewPetSize + previewPetInset : 16,
                      ),
                      child: copy,
                    ),
                  ),
                ),
                if (showPet)
                  Positioned(
                    right: previewPetInset,
                    bottom: previewPetInset,
                    child: DoorPet(petMotion, size: previewPetSize),
                  ),
              ],
            )
          : Row(
              children: <Widget>[
                Expanded(flex: 3, child: copy),
                if (showPet)
                  Expanded(
                    flex: 2,
                    child: Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: LayoutBuilder(
                        builder:
                            (
                              BuildContext context,
                              BoxConstraints constraints,
                            ) => Center(
                              child: DoorPet(
                                petMotion,
                                size: constraints.maxWidth.clamp(0.0, 184.0),
                              ),
                            ),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

class _PreviewCover extends StatelessWidget {
  const _PreviewCover({
    required this.path,
    required this.icon,
    required this.accent,
  });
  final String path;
  final IconData icon;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final Widget fallback = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[const Color(0xff20334d), accent],
        ),
      ),
      child: Align(
        alignment: const Alignment(.76, -.24),
        child: Transform.rotate(
          angle: -.14,
          child: Container(
            width: 108,
            height: 108,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: .15),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: Colors.white30),
            ),
            child: Icon(icon, size: 60, color: Colors.white70),
          ),
        ),
      ),
    );
    return path.trim().isEmpty
        ? fallback
        : CoverImage(
            path: path,
            fit: BoxFit.cover,
            cacheExtent: 600,
            errorBuilder: (_, _, _) => fallback,
          );
  }
}

class PencilGrid extends StatelessWidget {
  const PencilGrid({required this.actions, super.key});

  final List<HubAction> actions;

  @override
  Widget build(BuildContext context) {
    final ArcadePalette palette = context.arcade;
    final List<Color> accents = palette.dark
        ? const <Color>[
            Color(0xffffa390),
            Color(0xffa6cbff),
            Color(0xff8aded6),
            Color(0xffc5abff),
          ]
        : const <Color>[
            Color(0xffbb4836),
            Color(0xff285f9a),
            Color(0xff00766e),
            Color(0xff7047b7),
          ];
    return Material(
      color: palette.panel,
      borderRadius: BorderRadius.circular(18),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
        child: Column(
          children: <Widget>[
            for (int start = 0; start < actions.length; start += 4)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  for (int col = 0; col < 4; col++)
                    Expanded(
                      child: start + col >= actions.length
                          ? const SizedBox.shrink()
                          : InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: actions[start + col].open,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 7,
                                  horizontal: 2,
                                ),
                                child: Column(
                                  children: <Widget>[
                                    DecoratedBox(
                                      decoration: BoxDecoration(
                                        color: accents[col].withValues(
                                          alpha: .12,
                                        ),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Padding(
                                        padding: const EdgeInsets.all(8),
                                        child: Icon(
                                          actions[start + col].icon,
                                          color: accents[col],
                                          size: 20,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 5),
                                    Text(
                                      actions[start + col].label,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: palette.snow,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class PencilHeading extends StatelessWidget {
  const PencilHeading(this.label, {super.key});
  final String label;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 9),
    child: Text(
      label,
      style: TextStyle(
        color: context.arcade.snow,
        fontSize: 17,
        fontWeight: FontWeight.w800,
      ),
    ),
  );
}
