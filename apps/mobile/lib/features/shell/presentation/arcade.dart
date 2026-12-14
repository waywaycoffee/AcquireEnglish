import 'package:flutter/material.dart';

const Color night = Color(0xff19151f);
const Color panel = Color(0xff0c0912);
const Color tile = Color(0xff211b32);
const Color edge = Color(0xff403456);
const Color snow = Color(0xfff7f4ff);
const Color mist = Color(0xffbcb3d1);
const Color coral = Color(0xfff5715f);
const Color mint = Color(0xff7adba7);
const Color lilac = Color(0xffb69aff);
const Color gold = Color(0xffffc75d);
const List<Color> spectrum = <Color>[coral, mint, lilac, gold];

TextStyle arcadeText(
  double size, [
  Color color = snow,
  FontWeight weight = FontWeight.w700,
]) => TextStyle(fontSize: size, color: color, fontWeight: weight, height: 1.28);

class ArcadeSky extends CustomPainter {
  const ArcadeSky();
  @override
  void paint(Canvas canvas, Size size) {
    final Rect bounds = Offset.zero & size;
    canvas.drawRect(
      bounds,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            Color(0xff131019),
            Color(0xff211e29),
            Color(0xff301c24),
          ],
        ).createShader(bounds),
    );
    final Paint dot = Paint()..color = const Color(0x0effebdb);
    for (double y = 10; y < size.height; y += 20) {
      for (double x = 10; x < size.width; x += 20) {
        canvas.drawCircle(Offset(x, y), 1.2, dot);
      }
    }
  }

  @override
  bool shouldRepaint(ArcadeSky oldDelegate) => false;
}

class ArcadePanel extends StatelessWidget {
  const ArcadePanel({
    required this.child,
    this.padding = 12,
    this.color = panel,
    super.key,
  });
  final Widget child;
  final double padding;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: edge, width: 1.5),
      boxShadow: const <BoxShadow>[
        BoxShadow(color: Color(0xaa050308), offset: Offset(4, 5)),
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
        Expanded(child: Text(title, style: arcadeText(17))),
        trailing ?? Text(hint, style: arcadeText(11, mist)),
      ],
    ),
  );
}

class ArcadeTag extends StatelessWidget {
  const ArcadeTag(
    this.label, {
    this.color = gold,
    this.solid = false,
    super.key,
  });
  final String label;
  final Color color;
  final bool solid;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: solid ? color : const Color(0xff2c243e),
      borderRadius: BorderRadius.circular(9),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      child: Text(label, style: arcadeText(11, solid ? panel : color)),
    ),
  );
}

class ArcadeMeter extends StatelessWidget {
  const ArcadeMeter(
    this.value, {
    this.color = gold,
    this.count = 10,
    this.height = 8,
    super.key,
  });
  final double value;
  final double height;
  final Color color;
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
                color: const Color(0xff332b47),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: (value * count - i).clamp(0, 1),
                    child: Container(height: height, color: color),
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
    this.color = mint,
    this.end,
    super.key,
  });
  final IconData icon;
  final String label;
  final String detail;
  final Color color;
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
            color: color.withValues(alpha: .15),
            borderRadius: BorderRadius.circular(11),
          ),
          child: Icon(icon, color: color, size: 18),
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
                style: arcadeText(14),
              ),
              Text(detail, style: arcadeText(11, mist, FontWeight.w500)),
            ],
          ),
        ),
        if (end != null) end!,
      ],
    ),
  );
}

class ArcadeHero extends StatelessWidget {
  const ArcadeHero({
    required this.tag,
    required this.title,
    required this.subtitle,
    required this.action,
    required this.image,
    required this.onTap,
    required this.status,
    required this.value,
    this.caption = '进度',
    this.note = '',
    this.noteAction,
    this.extra = '',
    this.color = mint,
    this.leading,
    super.key,
  });
  final String tag;
  final String title;
  final String subtitle;
  final String action;
  final String image;
  final String caption;
  final String status;
  final String note;
  final Widget? noteAction;
  final String extra;
  final Widget? leading;
  final VoidCallback onTap;
  final double value;
  final Color color;
  @override
  Widget build(BuildContext context) {
    final bool compact = note.isEmpty;
    return ArcadePanel(
      padding: 14,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          LayoutBuilder(
            builder: (BuildContext context, BoxConstraints box) {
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
                        child: Image.asset(
                          'assets/img/$image',
                          fit: BoxFit.contain,
                          cacheWidth: 390,
                          excludeFromSemantics: true,
                        ),
                      ),
                    ),
                  Padding(
                    padding: EdgeInsets.only(
                      right: art ? box.maxWidth * .412 : 0,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        if (leading != null)
                          leading!
                        else
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: <Widget>[
                              ArcadeTag(tag, color: color, solid: true),
                              if (extra.isNotEmpty)
                                ArcadeTag(extra, color: mist),
                            ],
                          ),
                        SizedBox(height: compact ? 10 : 16),
                        Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: arcadeText(22),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          subtitle,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: arcadeText(12, mist, FontWeight.w500),
                        ),
                        SizedBox(height: compact ? 12 : 24),
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          spacing: 10,
                          children: <Widget>[
                            Text(caption, style: arcadeText(11, mist)),
                            Text(
                              status,
                              style: arcadeText(
                                11,
                                color == mint ? gold : color,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        ArcadeMeter(
                          value,
                          color: color == mint ? gold : color,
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
                              backgroundColor: coral,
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
                              style: arcadeText(15, Colors.white),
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
            const Divider(color: edge, height: 22),
            Row(
              children: <Widget>[
                const Icon(Icons.auto_awesome, size: 14, color: gold),
                const SizedBox(width: 6),
                Expanded(child: Text(note, style: arcadeText(11, gold))),
                if(noteAction!=null)noteAction!,
              ],
            ),
          ],
        ],
      ),
    );
  }
}
