import 'package:flutter/material.dart';

import 'arcade_hub_theme.dart';

/// Extra arcade quiz colors that the hub palette does not name yet.
class ArcadeQuizTone {
  const ArcadeQuizTone(this.arcade);
  final ArcadePalette arcade;

  bool get dark => arcade.dark;
  Color get gold => dark ? const Color(0xffFFC65C) : const Color(0xff8a5a00);
  Color get lav => dark ? const Color(0xffB79CFF) : const Color(0xff5b3db8);
  Color get hard => dark ? const Color(0xff0B0910) : const Color(0xffc9bddf);
  Color get coralShadow =>
      dark ? const Color(0xffB8462F) : const Color(0xff8d2b22);
  Color get pick => dark ? const Color(0xff2f2750) : const Color(0xffe4d9ff);
  Color get okBg => dark ? const Color(0xff1d3a30) : const Color(0xffd4efdf);
  Color get badBg => dark ? const Color(0xff5a2430) : const Color(0xfff4d4cf);
  Color get track => dark ? const Color(0xff332c48) : const Color(0xffd5cbe8);
  Color get now => dark ? const Color(0xfff2a65b) : const Color(0xffc56a12);
  Color get done => dark ? const Color(0xffFFC65C) : const Color(0xffd49212);
  Color get tagInk => dark ? const Color(0xff221040) : const Color(0xffffffff);
  Color get onCoral => const Color(0xffffffff);
}

extension ArcadeQuizTheme on BuildContext {
  ArcadeQuizTone get quiz => ArcadeQuizTone(arcade);
}

class ArcadeQuizSky extends CustomPainter {
  const ArcadeQuizSky(this.dark);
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
                  Color(0xff14101c),
                  Color(0xff1c1628),
                  Color(0xff241820),
                ]
              : const <Color>[
                  Color(0xfff3eefc),
                  Color(0xfff7f3ff),
                  Color(0xffffefe8),
                ],
        ).createShader(bounds),
    );
    final Paint glow = Paint()
      ..shader = RadialGradient(
        colors: dark
            ? const <Color>[Color(0x2ef26d5b), Color(0x00000000)]
            : const <Color>[Color(0x1ac33e31), Color(0x00000000)],
      ).createShader(Rect.fromCircle(
        center: Offset(size.width * 0.82, size.height * 0.08),
        radius: size.width * 0.42,
      ));
    canvas.drawRect(bounds, glow);
    final Paint dot = Paint()
      ..color = dark ? const Color(0x2ec9c2e0) : const Color(0x2e5b3db8);
    for (double y = 10; y < size.height; y += 20) {
      for (double x = 10; x < size.width; x += 20) {
        canvas.drawCircle(Offset(x, y), 1.15, dot);
      }
    }
  }

  @override
  bool shouldRepaint(ArcadeQuizSky oldDelegate) => dark != oldDelegate.dark;
}

class ArcadeQuizScaffold extends StatelessWidget {
  const ArcadeQuizScaffold({
    super.key,
    required this.title,
    required this.body,
    this.chip,
    this.actions = const <Widget>[],
    this.bottom,
    this.onBack,
  });

  final String title;
  final String? chip;
  final List<Widget> actions;
  final Widget body;
  final Widget? bottom;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final ArcadePalette arcade = context.arcade;
    final ArcadeQuizTone tone = context.quiz;
    return Scaffold(
      backgroundColor: arcade.night,
      body: Stack(
        children: <Widget>[
          Positioned.fill(
            child: CustomPaint(painter: ArcadeQuizSky(arcade.dark)),
          ),
          SafeArea(
            child: Column(
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                  child: Row(
                    children: <Widget>[
                      BackButton(
                        color: arcade.snow,
                        onPressed: onBack ?? () => Navigator.of(context).maybePop(),
                        style: IconButton.styleFrom(
                          backgroundColor: arcade.tile,
                          side: BorderSide(color: arcade.edge),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          minimumSize: const Size(36, 36),
                          padding: EdgeInsets.zero,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: arcade.snow,
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      ...actions,
                      if (chip != null) ...<Widget>[
                        const SizedBox(width: 8),
                        Container(
                          height: 26,
                          padding: const EdgeInsets.symmetric(horizontal: 9),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: arcade.tile,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: arcade.edge),
                          ),
                          child: Text(
                            chip!,
                            style: TextStyle(
                              color: tone.gold,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                Expanded(child: body),
                if (bottom != null) bottom!,
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class ArcadeQuizMeta extends StatelessWidget {
  const ArcadeQuizMeta({
    super.key,
    required this.left,
    required this.right,
  });
  final String left;
  final String right;

  @override
  Widget build(BuildContext context) {
    final TextStyle style = TextStyle(
      color: context.arcade.mist,
      fontSize: 13,
      fontWeight: FontWeight.w700,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 0),
      child: Row(
        children: <Widget>[
          Expanded(child: Text(left, style: style)),
          Text(right, style: style),
        ],
      ),
    );
  }
}

class ArcadeSegmentedProgress extends StatelessWidget {
  const ArcadeSegmentedProgress({
    super.key,
    required this.total,
    required this.index,
  });
  final int total;
  final int index;

  @override
  Widget build(BuildContext context) {
    final ArcadeQuizTone tone = context.quiz;
    final int count = total <= 0 ? 1 : total;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
      child: Row(
        children: <Widget>[
          for (int i = 0; i < count; i++) ...<Widget>[
            if (i > 0) const SizedBox(width: 4),
            Expanded(
              child: Container(
                height: 10,
                decoration: BoxDecoration(
                  color: i < index
                      ? tone.done
                      : i == index
                          ? tone.now
                          : tone.track,
                  borderRadius: BorderRadius.circular(5),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class ArcadeStemCard extends StatelessWidget {
  const ArcadeStemCard({
    super.key,
    required this.child,
    this.tags = const <Widget>[],
  });
  final List<Widget> tags;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final ArcadePalette arcade = context.arcade;
    final ArcadeQuizTone tone = context.quiz;
    return Padding(
      padding: const EdgeInsets.only(top: 6, right: 5, bottom: 6),
      child: Stack(
        children: <Widget>[
          Positioned(
            left: 5,
            top: 6,
            right: 0,
            bottom: 0,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: tone.hard,
                borderRadius: BorderRadius.circular(18),
              ),
            ),
          ),
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(right: 5, bottom: 6),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
            decoration: BoxDecoration(
              color: arcade.panel,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: arcade.edge, width: 1.5),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                if (tags.isNotEmpty) ...<Widget>[
                  Wrap(spacing: 6, runSpacing: 6, children: tags),
                  const SizedBox(height: 12),
                ],
                child,
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class ArcadeTag extends StatelessWidget {
  const ArcadeTag(this.label, {super.key, this.ghost = false});
  final String label;
  final bool ghost;

  @override
  Widget build(BuildContext context) {
    final ArcadePalette arcade = context.arcade;
    final ArcadeQuizTone tone = context.quiz;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: ghost ? arcade.tile : tone.lav,
        borderRadius: BorderRadius.circular(6),
        border: ghost ? Border.all(color: arcade.edge) : null,
      ),
      child: Text(
        label,
        style: TextStyle(
          color: ghost ? arcade.mist : tone.tagInk,
          fontSize: 11,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

enum ArcadeOptionState { idle, picked, correct, wrong }

class ArcadeOption extends StatelessWidget {
  const ArcadeOption({
    super.key,
    required this.label,
    required this.text,
    required this.onTap,
    this.state = ArcadeOptionState.idle,
  });

  final String label;
  final String text;
  final VoidCallback? onTap;
  final ArcadeOptionState state;

  @override
  Widget build(BuildContext context) {
    final ArcadePalette arcade = context.arcade;
    final ArcadeQuizTone tone = context.quiz;
    final Color border = switch (state) {
      ArcadeOptionState.picked => tone.lav,
      ArcadeOptionState.correct => arcade.mint,
      ArcadeOptionState.wrong => arcade.coral,
      ArcadeOptionState.idle => arcade.edge,
    };
    final Color fill = switch (state) {
      ArcadeOptionState.picked => tone.pick,
      ArcadeOptionState.correct => tone.okBg,
      ArcadeOptionState.wrong => tone.badBg,
      ArcadeOptionState.idle => arcade.panel,
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: fill,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 52),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: border, width: 1.5),
            ),
            child: Row(
              children: <Widget>[
                Container(
                  width: 28,
                  height: 28,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: arcade.tile,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Text(
                    label,
                    style: TextStyle(
                      color: tone.lav,
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    text,
                    style: TextStyle(
                      color: arcade.snow,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class ArcadeQuizCta extends StatelessWidget {
  const ArcadeQuizCta({
    super.key,
    required this.label,
    required this.onPressed,
    this.busy = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final ArcadePalette arcade = context.arcade;
    final ArcadeQuizTone tone = context.quiz;
    final bool enabled = onPressed != null && !busy;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 16),
      child: SizedBox(
        height: 57,
        child: Stack(
          children: <Widget>[
            Positioned(
              left: 0,
              right: 0,
              top: 5,
              height: 52,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: enabled ? tone.coralShadow : arcade.edge,
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: 52,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: enabled ? arcade.coral : arcade.tile,
                  foregroundColor: enabled ? tone.onCoral : arcade.mist,
                  disabledBackgroundColor: arcade.tile,
                  disabledForegroundColor: arcade.mist,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  textStyle: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                onPressed: enabled ? onPressed : null,
                child: busy
                    ? SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: tone.onCoral,
                        ),
                      )
                    : Text(label),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ArcadeFeedbackBanner extends StatelessWidget {
  const ArcadeFeedbackBanner({
    super.key,
    required this.text,
    required this.ok,
  });
  final String text;
  final bool ok;

  @override
  Widget build(BuildContext context) {
    final ArcadePalette arcade = context.arcade;
    final ArcadeQuizTone tone = context.quiz;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(18, 0, 18, 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: ok ? tone.okBg : tone.badBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: ok ? arcade.mint : arcade.coral),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: ok ? arcade.mint : arcade.coral,
          fontSize: 13,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
