import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../word_guard/presentation/pet_companion.dart';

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
    super.key,
  });

  final String title, subtitle, action;
  final DoorPetMotion petMotion;
  final VoidCallback onPressed;
  final HubTint tint;
  final double height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool showPet = ref.watch(petCompanionEnabledProvider);
    final ArcadePalette palette = context.arcade;
    final Color accent = Color(tint.ink);
    return Container(
      constraints: BoxConstraints(minHeight: height),
      decoration: BoxDecoration(
        color: Color(palette.dark ? tint.dark : tint.light),
        borderRadius: BorderRadius.circular(22),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: <Widget>[
          Expanded(
            flex: 3,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 2, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    style: TextStyle(
                      color: palette.snow,
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: TextStyle(color: palette.mist, fontSize: 12),
                  ),
                  const SizedBox(height: 10),
                  FilledButton(
                    onPressed: onPressed,
                    style: FilledButton.styleFrom(
                      backgroundColor: palette.dark ? Colors.white : accent,
                      foregroundColor: palette.dark ? accent : Colors.white,
                    ),
                    child: Text(action),
                  ),
                ],
              ),
            ),
          ),
          if (showPet)
            Expanded(
              flex: 2,
              child: Padding(
                padding: const EdgeInsets.only(right: 8),
                child: LayoutBuilder(
                  builder: (BuildContext context, BoxConstraints constraints) =>
                      Center(
                        child: DoorPet(
                          petMotion,
                          size: constraints.maxWidth.clamp(0.0, 164.0),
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
