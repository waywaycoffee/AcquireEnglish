import 'package:flutter/material.dart';

import '../../../constants/assets.dart';
import '../../../constants/endpoints.dart';
import '../../digital_human/presentation/widgets/coach_portrait_frame.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';

/// Approved 伴学课 / 互动识词课 scenic plate (OSS + ECS `/media/misc`).
///
/// Never ship the JPG inside the APK — resolve via MEDIA public host.
class CompanionCourseMedia {
  CompanionCourseMedia._();

  static const String bgRelative = 'misc/companion/bg_companion_clean.jpg';

  /// Stable public URL (ECS nginx /media). Prefer this over signed OSS URLs.
  static String get scenicBackgroundUrl {
    final String base = Endpoints.normalizeBaseUrl(Endpoints.baseUrl)
        .replaceAll(RegExp(r'/+$'), '');
    return '$base/media/$bgRelative';
  }
}

/// Color tokens from approved photo-tutor-course exports.
class CompanionCourseTokens {
  CompanionCourseTokens._();

  static const Color card = Color(0xE614203A);
  static const Color cardSolid = Color(0xFF14203A);
  static const Color cardGlow = Color(0xFF4AA8FF);
  static const Color lime = Color(0xFFB8F24A);
  static const Color cyan = Color(0xFF5EE7FF);
  static const Color star = Color(0xFFFFE566);
  static const Color text = Color(0xFFF7F4FF);
  static const Color muted = Color(0xFFB8B0D0);
  static const Color pill = Color(0xFF243048);
  static const Color mintCta = Color(0xFF8EF06A);
  static const Color coral = Color(0xFFFF8A7A);
  static const Color gold = Color(0xFFFFC857);
  static const Color lavender = Color(0xFFC4A8FF);
  static const Color celebrateBorder = Color(0xFF8EF06A);
}

/// Full-bleed night-sky scenic stage: digital-human TOP reserved, mid overlays,
/// bottom cat/dog stay visible when mid content is not too tall.
class CompanionScenicShell extends StatelessWidget {
  const CompanionScenicShell({
    required this.child,
    this.topBar,
    this.showBottomBrand = true,
    this.safeArea = true,
    super.key,
  });

  final Widget child;
  final Widget? topBar;
  final bool showBottomBrand;
  final bool safeArea;

  @override
  Widget build(BuildContext context) {
    final Widget body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (topBar != null) topBar!,
        Expanded(child: child),
        if (showBottomBrand)
          const Padding(
            padding: EdgeInsets.only(bottom: 10),
            child: CompanionBottomBrand(),
          ),
      ],
    );
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        const CompanionScenicBackdrop(),
        if (safeArea) SafeArea(child: body) else body,
      ],
    );
  }
}

class CompanionScenicBackdrop extends StatelessWidget {
  const CompanionScenicBackdrop({super.key});

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: <Color>[
                Color(0xFF1A1240),
                Color(0xFF2A1A55),
                Color(0xFF163528),
              ],
            ),
          ),
        ),
        Image.network(
          CompanionCourseMedia.scenicBackgroundUrl,
          fit: BoxFit.cover,
          alignment: Alignment.center,
          filterQuality: FilterQuality.medium,
          errorBuilder: (_, __, ___) => const SizedBox.expand(),
          loadingBuilder: (
            BuildContext context,
            Widget child,
            ImageChunkEvent? progress,
          ) {
            if (progress == null) return child;
            return const SizedBox.expand();
          },
        ),
        // Soft veil so mid cards stay readable without hiding pets.
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: <Color>[
                Color(0x33081228),
                Color(0x14081228),
                Color(0x22081218),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class CompanionTopLogoBadge extends StatelessWidget {
  const CompanionTopLogoBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.42),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: CompanionCourseTokens.cyan.withValues(alpha: 0.35),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: Image.asset(
              Assets.logo,
              width: 22,
              height: 22,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => const Icon(
                Icons.auto_awesome,
                size: 18,
                color: CompanionCourseTokens.cyan,
              ),
            ),
          ),
          const SizedBox(width: 6),
          const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                'Acquire English',
                style: TextStyle(
                  color: CompanionCourseTokens.text,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  height: 1.05,
                ),
              ),
              Text(
                '爱快英语',
                style: TextStyle(
                  color: CompanionCourseTokens.muted,
                  fontSize: 9,
                  fontWeight: FontWeight.w700,
                  height: 1.05,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class CompanionBottomBrand extends StatelessWidget {
  const CompanionBottomBrand({super.key});

  @override
  Widget build(BuildContext context) {
    return Text(
      'Acquire English',
      textAlign: TextAlign.center,
      style: TextStyle(
        color: Colors.white.withValues(alpha: 0.88),
        fontSize: 18,
        fontWeight: FontWeight.w600,
        fontStyle: FontStyle.italic,
        letterSpacing: 0.4,
        shadows: const <Shadow>[
          Shadow(color: Color(0x88000000), blurRadius: 8),
        ],
      ),
    );
  }
}

/// Glass mid card used by lobby / teach / score / celebrate overlays.
class CompanionGlassCard extends StatelessWidget {
  const CompanionGlassCard({
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(16, 14, 16, 14),
    this.borderColor = CompanionCourseTokens.cardGlow,
    this.borderWidth = 1.4,
    this.radius = 22,
    super.key,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color borderColor;
  final double borderWidth;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: CompanionCourseTokens.card,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: borderColor, width: borderWidth),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: borderColor.withValues(alpha: 0.22),
            blurRadius: 18,
            spreadRadius: 0,
          ),
        ],
      ),
      child: child,
    );
  }
}

/// Keep the same status ring and caption for both portrait shapes.
class CompanionCircularStage extends StatelessWidget {
  const CompanionCircularStage({
    required this.child,
    this.caption,
    this.diameter = 118,
    this.fullBody = false,
    this.ringColor = CompanionCourseTokens.cyan,
    this.ringWidth = 3,
    this.captionGap = 8,
    super.key,
  });

  final Widget child;
  final String? caption;
  final double diameter;
  final bool fullBody;
  final Color ringColor;
  final double ringWidth;
  final double captionGap;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        SizedBox.square(
          dimension: diameter,
          child: CoachPortraitFrame(
            fullBody: fullBody,
            frame: BoxDecoration(
              border: Border.all(color: ringColor, width: ringWidth),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: ringColor.withValues(alpha: 0.35),
                  blurRadius: diameter < 90 ? 10 : 16,
                  spreadRadius: 1,
                ),
              ],
            ),
            child: child,
          ),
        ),
        if ((caption ?? '').trim().isNotEmpty) ...<Widget>[
          SizedBox(height: captionGap),
          Text(
            caption!.trim(),
            style: TextStyle(
              color: CompanionCourseTokens.muted,
              fontSize: diameter < 90 ? 11 : 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ],
    );
  }
}

class CompanionLimeButton extends StatelessWidget {
  const CompanionLimeButton({
    required this.label,
    required this.onPressed,
    this.icon,
    this.dense = false,
    this.progress,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool dense;

  /// When set, fills left→right across the green CTA (0–1). Values ≤0 or ≥1
  /// show an indeterminate sweep still painted on the button itself.
  final double? progress;

  @override
  Widget build(BuildContext context) {
    final bool showProgress = progress != null;
    final double? determinate = showProgress &&
            progress! > 0 &&
            progress! < 1
        ? progress!.clamp(0.04, 0.98)
        : null;
    final Color ink = const Color(0xFF102010);
    final double vertical = dense ? 10.0 : 14.0;
    final BorderRadius radius = BorderRadius.circular(999);

    if (!showProgress) {
      final ButtonStyle style = FilledButton.styleFrom(
        backgroundColor: CompanionCourseTokens.mintCta,
        foregroundColor: ink,
        disabledBackgroundColor:
            CompanionCourseTokens.mintCta.withValues(alpha: 0.45),
        padding: EdgeInsets.symmetric(vertical: vertical),
        visualDensity: dense ? VisualDensity.compact : VisualDensity.standard,
        shape: RoundedRectangleBorder(borderRadius: radius),
      );
      final Text labelText = Text(
        label,
        style: TextStyle(
          fontWeight: FontWeight.w900,
          fontSize: dense ? 14 : 15,
        ),
      );
      return SizedBox(
        width: double.infinity,
        child: icon == null
            ? FilledButton(
                onPressed: onPressed,
                style: style,
                child: labelText,
              )
            : FilledButton.icon(
                onPressed: onPressed,
                style: style,
                icon: Icon(icon, size: dense ? 16 : 18),
                label: labelText,
              ),
      );
    }

    return SizedBox(
      width: double.infinity,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onPressed,
          borderRadius: radius,
          child: Ink(
            decoration: BoxDecoration(
              borderRadius: radius,
              color: CompanionCourseTokens.mintCta.withValues(alpha: 0.32),
            ),
            child: ClipRRect(
              borderRadius: radius,
              child: Stack(
                alignment: Alignment.center,
                children: <Widget>[
                  Positioned.fill(
                    child: determinate == null
                        ? LinearProgressIndicator(
                            minHeight: dense ? 40 : 48,
                            backgroundColor: Colors.transparent,
                            color: CompanionCourseTokens.mintCta
                                .withValues(alpha: 0.92),
                          )
                        : Align(
                            alignment: Alignment.centerLeft,
                            child: FractionallySizedBox(
                              widthFactor: determinate,
                              heightFactor: 1,
                              child: const ColoredBox(
                                color: CompanionCourseTokens.mintCta,
                              ),
                            ),
                          ),
                  ),
                  Padding(
                    padding: EdgeInsets.symmetric(
                      vertical: vertical,
                      horizontal: 16,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        if (icon != null) ...<Widget>[
                          Icon(icon, size: dense ? 16 : 18, color: ink),
                          const SizedBox(width: 8),
                        ],
                        Flexible(
                          child: Text(
                            label,
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: ink,
                              fontWeight: FontWeight.w900,
                              fontSize: dense ? 14 : 15,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Soft dark shell color for dialogs/sheets that sit on scenic stage.
Color companionSheetBackground() => CompanionCourseTokens.cardSolid;

/// Prefer scenic tokens when painting companion course chrome; fall back to
/// app dark tokens for non-scenic surfaces.
Color companionCanvasFallback() => AppDesignTokens.softWhite;
