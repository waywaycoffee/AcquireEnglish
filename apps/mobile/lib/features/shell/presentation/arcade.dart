import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../word_guard/domain/word_guard_collectibles.dart';
import '../../word_guard/presentation/fx/mochu_media.dart';
import '../../word_guard/presentation/pet_companion.dart';
import '../../word_guard/presentation/word_guard_collectibles_provider.dart';

extension ArcadeTheme on BuildContext {
  ArcadePalette get arcade =>
      ArcadePalette(Theme.of(this).brightness == Brightness.dark);
}

class ArcadePalette {
  const ArcadePalette(this.dark);
  final bool dark;
  Color get night => dark ? const Color(0xff19151f) : const Color(0xfff5f3ff);
  Color get panel => dark ? const Color(0xff0c0912) : const Color(0xffffffff);
  Color get tile => dark ? const Color(0xff211b32) : const Color(0xfff1edfc);
  Color get edge => dark ? const Color(0xff403456) : const Color(0xffd8cfea);
  Color get snow => dark ? const Color(0xfff7f4ff) : const Color(0xff241e38);
  Color get mist => dark ? const Color(0xffbcb3d1) : const Color(0xff625a77);
  Color get coral => dark ? const Color(0xfff5715f) : const Color(0xffc33e31);
  Color get mint => dark ? const Color(0xff7adba7) : const Color(0xff16744e);
  Color get lilac => dark ? const Color(0xffb69aff) : const Color(0xff7047b7);
  Color get gold => dark ? const Color(0xffffc75d) : const Color(0xff925700);
  List<Color> get spectrum => <Color>[coral, mint, lilac, gold];
  TextStyle text(
    double size, [
    Color? color,
    FontWeight weight = FontWeight.w700,
  ]) => TextStyle(
    fontSize: size,
    color: color ?? snow,
    fontWeight: weight,
    height: 1.28,
  );
}

class ArcadeSky extends CustomPainter {
  const ArcadeSky(this.dark);
  final bool dark;
  @override
  void paint(Canvas canvas, Size size) {
    final Rect bounds = Offset.zero & size;
    canvas.drawRect(
      bounds,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: dark
              ? const <Color>[
                  Color(0xff131019),
                  Color(0xff211e29),
                  Color(0xff301c24),
                ]
              : const <Color>[
                  Color(0xfff4f0ff),
                  Color(0xfff9f7ff),
                  Color(0xffffede5),
                ],
        ).createShader(bounds),
    );
    final Paint dot = Paint()
      ..color = dark ? const Color(0x0effebdb) : const Color(0x187047b7);
    for (double y = 10; y < size.height; y += 20) {
      for (double x = 10; x < size.width; x += 20) {
        canvas.drawCircle(Offset(x, y), 1.2, dot);
      }
    }
  }

  @override
  bool shouldRepaint(ArcadeSky oldDelegate) => dark != oldDelegate.dark;
}

class ArcadePanel extends StatelessWidget {
  const ArcadePanel({
    required this.child,
    this.padding = 12,
    this.color,
    super.key,
  });
  final Widget child;
  final double padding;
  final Color? color;
  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: color ?? context.arcade.panel,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: context.arcade.edge, width: 1.5),
      boxShadow: <BoxShadow>[
        BoxShadow(
          color: context.arcade.dark
              ? const Color(0xaa050308)
              : const Color(0x257047b7),
          offset: const Offset(3, 4),
        ),
      ],
    ),
    padding: EdgeInsets.all(padding),
    child: child,
  );
}

class ArcadeTitle extends StatelessWidget {
  const ArcadeTitle(this.title, {this.hint = '', this.trailing, super.key});
  final String title;
  final String hint;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 10),
    child: Row(
      children: <Widget>[
        Expanded(flex: 2, child: Text(title, style: context.arcade.text(17))),
        const SizedBox(width: 6),
        if (trailing != null)
          trailing!
        else
          Expanded(
            flex: 3,
            child: Text(
              hint,
              textAlign: TextAlign.end,
              style: context.arcade.text(11, context.arcade.mist),
            ),
          ),
      ],
    ),
  );
}

class ArcadeTag extends StatelessWidget {
  const ArcadeTag(this.label, {this.color, this.solid = false, super.key});
  final String label;
  final Color? color;
  final bool solid;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: solid
          ? (color ?? context.arcade.gold)
          : (context.arcade.dark
                ? const Color(0xff2c243e)
                : context.arcade.tile),
      borderRadius: BorderRadius.circular(9),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      child: Text(
        label,
        style: context.arcade.text(
          11,
          solid ? context.arcade.panel : (color ?? context.arcade.gold),
        ),
      ),
    ),
  );
}

class ArcadeMeter extends StatelessWidget {
  const ArcadeMeter(
    this.value, {
    this.color,
    this.count = 10,
    this.height = 8,
    super.key,
  });
  final double value;
  final double height;
  final Color? color;
  final int count;
  @override
  Widget build(BuildContext context) => Semantics(
    value: '${(value.clamp(0, 1) * 100).round()}%',
    child: Row(
      spacing: 3,
      children: <Widget>[
        for (int i = 0; i < count; i++)
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: ColoredBox(
                color: context.arcade.dark
                    ? const Color(0xff332b47)
                    : context.arcade.edge,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: (value * count - i).clamp(0, 1),
                    child: Container(
                      height: height,
                      color: color ?? context.arcade.gold,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

class ArcadeRow extends StatelessWidget {
  const ArcadeRow({
    required this.icon,
    required this.label,
    required this.detail,
    required this.onTap,
    this.color,
    this.end,
    super.key,
  });
  final IconData icon;
  final String label;
  final String detail;
  final Color? color;
  final VoidCallback onTap;
  final Widget? end;
  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onTap,
    style: TextButton.styleFrom(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    child: Row(
      children: <Widget>[
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: (color ?? context.arcade.mint).withValues(alpha: .15),
            borderRadius: BorderRadius.circular(11),
          ),
          child: Icon(icon, color: color ?? context.arcade.mint, size: 18),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.arcade.text(14),
              ),
              Text(
                detail,
                style: context.arcade.text(
                  11,
                  context.arcade.mist,
                  FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
        if (end != null) end!,
      ],
    ),
  );
}

/// The illustration belongs to the card, not the occasional shell greeting.
enum DoorPetMotion {
  watch(['', 'love', 'eat']),
  read(['', 'sleep', 'love']),
  speak(['love', '', 'eat']),
  study(['', 'eat', 'love']),
  play(['attack', '', 'love', 'eat', 'sleep']),
  profile(['love', 'eat', '']);

  const DoorPetMotion(this.clips);
  final List<String> clips;
}

class _DoorPet extends ConsumerStatefulWidget {
  const _DoorPet(this.motion, this.original, {this.small = false});
  final DoorPetMotion motion;
  final Widget original;
  final bool small;
  @override
  ConsumerState<_DoorPet> createState() => _DoorPetState();
}

class _DoorPetState extends ConsumerState<_DoorPet> {
  int index = 0;
  @override
  Widget build(BuildContext context) {
    if (widget.motion != DoorPetMotion.play &&
        !ref.watch(petCompanionEnabledProvider)) {
      return widget.small ? const SizedBox.shrink() : widget.original;
    }
    final WordGuardPetId pet = ref.watch(
      wordGuardCollectiblesProvider.select((s) => s.equippedPet),
    );
    final List<String> clips = widget.motion.clips;
    final String clip = clips[index % clips.length];
    final String id = clip.isEmpty ? pet.name : '${pet.name}_$clip';
    final String name = petDef(pet).name;
    final bool quiet = MediaQuery.disableAnimationsOf(context);
    final String caption = ForestFilm.petActions[clip] ?? '换动作';
    return LayoutBuilder(
      builder: (context, box) {
        final double size = widget.small
            ? 46
            : box.maxWidth
                  .clamp(0.0, 168.0)
                  .clamp(0.0, (box.maxHeight - 34).clamp(0.0, double.infinity));
        return Semantics(
          label: '$name · $caption',
          hint: quiet ? null : '点一下换动作',
          button: !quiet,
          child: GestureDetector(
            key: ValueKey<String>('door-pet-${widget.motion.name}'),
            behavior: HitTestBehavior.opaque,
            onTap: quiet
                ? null
                : () => setState(() => index = (index + 1) % clips.length),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                SizedBox.square(
                  dimension: size,
                  child: ForestPortrait(
                    id: id,
                    size: size,
                    fallback: ForestFilm.byId(pet.name).poster(size),
                  ),
                ),
                if (!widget.small && !quiet) ...<Widget>[
                  const SizedBox(height: 6),
                  SizedBox(
                    height: 22,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(
                            Icons.touch_app_rounded,
                            size: 15,
                            color: context.arcade.mist,
                          ),
                          Text(
                            ' $name · $caption',
                            style: context.arcade.text(12, context.arcade.mist),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class ArcadeHero extends StatelessWidget {
  const ArcadeHero({
    required this.tag,
    required this.title,
    required this.subtitle,
    required this.action,
    required this.image,
    this.petMotion,
    required this.onTap,
    required this.status,
    required this.value,
    this.caption = '进度',
    this.note = '',
    this.noteAction,
    this.extra = '',
    this.color,
    this.leading,
    super.key,
  });
  final String tag;
  final String title;
  final String subtitle;
  final String action;
  final DoorPetMotion? petMotion;
  final String image;
  final String caption;
  final String status;
  final String note;
  final Widget? noteAction;
  final String extra;
  final Widget? leading;
  final VoidCallback onTap;
  final double value;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final Color color = this.color ?? context.arcade.mint;
    final bool compact = note.isEmpty;
    return ArcadePanel(
      padding: 14,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          LayoutBuilder(
            builder: (BuildContext context, BoxConstraints box) {
              final Widget original = Image.asset(
                'assets/img/$image',
                fit: BoxFit.contain,
                cacheWidth: 390,
                excludeFromSemantics: true,
              );
              final bool art =
                  box.maxWidth >= 270 &&
                  MediaQuery.textScalerOf(context).scale(14) < 20;
              return Stack(
                children: <Widget>[
                  if (art)
                    Positioned(
                      top: 0,
                      bottom: 0,
                      right: 0,
                      width: box.maxWidth * .41,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: RadialGradient(
                            radius: .75,
                            colors: <Color>[
                              color.withValues(alpha: .34),
                              color.withValues(alpha: 0),
                            ],
                          ),
                        ),
                        child: petMotion == null
                            ? original
                            : _DoorPet(petMotion!, original),
                      ),
                    ),
                  Padding(
                    padding: EdgeInsets.only(
                      right: art ? box.maxWidth * .412 : 0,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        if (!art && petMotion != null)
                          Align(
                            alignment: Alignment.centerRight,
                            child: _DoorPet(petMotion!, original, small: true),
                          ),
                        if (leading != null)
                          leading!
                        else
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: <Widget>[
                              ArcadeTag(tag, color: color, solid: true),
                              if (extra.isNotEmpty)
                                ArcadeTag(extra, color: context.arcade.mist),
                            ],
                          ),
                        SizedBox(height: compact ? 10 : 16),
                        Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: context.arcade.text(22),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          subtitle,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: context.arcade.text(
                            12,
                            context.arcade.mist,
                            FontWeight.w500,
                          ),
                        ),
                        SizedBox(height: compact ? 12 : 24),
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          spacing: 10,
                          children: <Widget>[
                            Text(
                              caption,
                              style: context.arcade.text(
                                11,
                                context.arcade.mist,
                              ),
                            ),
                            Text(
                              status,
                              style: context.arcade.text(
                                11,
                                color == context.arcade.mint
                                    ? context.arcade.gold
                                    : color,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        ArcadeMeter(
                          value,
                          color: color == context.arcade.mint
                              ? context.arcade.gold
                              : color,
                          count: 8,
                          height: 10,
                        ),
                        SizedBox(height: compact ? 9 : 18),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(13),
                            boxShadow: const <BoxShadow>[
                              BoxShadow(
                                color: Color(0xffae402c),
                                offset: Offset(0, 5),
                              ),
                            ],
                          ),
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              minimumSize: const Size(148, 46),
                              backgroundColor: context.arcade.coral,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(13),
                              ),
                            ),
                            onPressed: onTap,
                            label: Text(
                              action,
                              style: context.arcade.text(15, Colors.white),
                            ),
                            icon: const Icon(
                              Icons.arrow_forward_rounded,
                              size: 17,
                            ),
                            iconAlignment: IconAlignment.end,
                          ),
                        ),
                        const SizedBox(height: 6),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
          if (!compact) ...<Widget>[
            Divider(color: context.arcade.edge, height: 22),
            Row(
              children: <Widget>[
                Icon(Icons.auto_awesome, size: 14, color: context.arcade.gold),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    note,
                    style: context.arcade.text(11, context.arcade.gold),
                  ),
                ),
                if (noteAction != null) noteAction!,
              ],
            ),
          ],
        ],
      ),
    );
  }
}
