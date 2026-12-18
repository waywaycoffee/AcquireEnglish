import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../perf/frame_jank_meter.dart';

import '../../../ear_grind/data/ear_grind_controller.dart';
import '../../../ear_grind/presentation/widgets/ear_grind_floating_cd.dart';
import '../../../navigation/presentation/navigation_destination.dart';
import '../../../navigation/presentation/shell_tab_bar.dart';
import '../../../navigation/presentation/sidebar_collapsed_provider.dart';
import '../../../onboarding/presentation/feature_tour_overlay.dart';
import '../../../onboarding/presentation/feature_tour_provider.dart';
import '../continue_learning_button.dart';
import 'app_design_tokens.dart';
import 'arcade_hub_theme.dart';

class PadScaffold extends ConsumerStatefulWidget {
  const PadScaffold({
    required this.currentDestination,
    required this.body,
    super.key,
    this.topBar,
    this.useBottomTabWhenPortrait = true,
    this.showNavigation = true,
    this.showContinueLearning = true,
    this.backgroundColor,
    this.autoCollapseSidebar,
    this.arcadeHub = false,
  });

  final AppNavDestination currentDestination;
  final Widget body;
  final Widget? topBar;

  /// Kept for call-site compatibility; bottom tabs are retired (left rail only).
  final bool useBottomTabWhenPortrait;
  final bool showNavigation;
  final bool showContinueLearning;

  /// Flat canvas override (e.g. library parchment). Skips bubble backdrop.
  final Color? backgroundColor;
  final bool arcadeHub;

  /// When null, non-home destinations auto-collapse the left rail.
  /// Only 学习首页 (`AppNavDestination.home`) keeps manual expand/collapse.
  final bool? autoCollapseSidebar;

  static bool isHomeHubDestination(AppNavDestination destination) {
    return destination == AppNavDestination.home;
  }

  @override
  ConsumerState<PadScaffold> createState() => _PadScaffoldState();
}

class _PadScaffoldState extends ConsumerState<PadScaffold> {
  AppNavDestination? _collapsedForDestination;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeAutoCollapse());
  }

  @override
  void didUpdateWidget(covariant PadScaffold oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentDestination != widget.currentDestination ||
        oldWidget.autoCollapseSidebar != widget.autoCollapseSidebar ||
        oldWidget.showNavigation != widget.showNavigation) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _maybeAutoCollapse());
    }
  }

  bool get _shouldAutoCollapse {
    if (!widget.showNavigation) return false;
    if (widget.autoCollapseSidebar != null) {
      return widget.autoCollapseSidebar!;
    }
    return !PadScaffold.isHomeHubDestination(widget.currentDestination);
  }

  void _maybeAutoCollapse() {
    if (!mounted) return;
    final SidebarCollapsedNotifier rail = ref.read(
      sidebarCollapsedProvider.notifier,
    );
    rail.noteDestination(
      widget.currentDestination,
      autoCollapse: _shouldAutoCollapse,
    );
    if (!_shouldAutoCollapse) return;
    // Keep a local guard so we don't spam ensure on every rebuild.
    if (_collapsedForDestination == widget.currentDestination) return;
    _collapsedForDestination = widget.currentDestination;
    unawaited(rail.ensureAutoCollapsedFor(widget.currentDestination));
  }

  @override
  Widget build(BuildContext context) {
    final Stopwatch scaffoldSw = Stopwatch()..start();
    final Widget built = _buildScaffold(context);
    FrameJankMeter.spanAccum('scaffold.build', scaffoldSw.elapsedMicroseconds);
    return built;
  }

  Widget _buildScaffold(BuildContext context) {
    final Color scaffoldColor =
        widget.backgroundColor ??
        (widget.arcadeHub ? context.arcade.night : AppDesignTokens.softWhite);
    final bool tourActive = ref.watch(
      featureTourProvider.select((FeatureTourState state) => state.active),
    );
    final Widget content = _PadBackdrop(
      flatColor: widget.backgroundColor,
      arcade: widget.arcadeHub,
      child: Column(
        children: <Widget>[
          if (widget.topBar != null) widget.topBar!,
          Expanded(child: RepaintBoundary(child: widget.body)),
        ],
      ),
    );

    final bool earGrindActive = ref.watch(
      earGrindProvider.select((EarGrindState s) => s.session != null),
    );
    final Widget scaffold = Scaffold(
      backgroundColor: scaffoldColor,
      floatingActionButton: widget.showContinueLearning && !earGrindActive
          ? const ContinueLearningButton()
          : null,
      // Let Scaffold measure the bar so the resume button clears it,
      // including the system gesture inset.
      bottomNavigationBar: widget.showNavigation
          ? ShellTabBar(
              current: widget.currentDestination,
              attachTourKeys: tourActive,
              arcade: widget.arcadeHub,
            )
          : null,
      body: SafeArea(top: false, bottom: false, child: content),
    );

    final Widget withCd = Stack(
      fit: StackFit.expand,
      children: <Widget>[
        scaffold,
        // Ear-grind CD stays here; companion ball is hosted once in MyApp
        // so every visited PadScaffold does not keep its own Riverpod watchers.
        const EarGrindFloatingCd(),
        if (tourActive) const FeatureTourOverlay(),
      ],
    );
    return withCd;
  }
}

class _PadBackdrop extends StatelessWidget {
  const _PadBackdrop({
    required this.child,
    this.flatColor,
    required this.arcade,
  });

  final Widget child;
  final Color? flatColor;
  final bool arcade;

  @override
  Widget build(BuildContext context) {
    if (arcade) {
      return CustomPaint(painter: ArcadeSky(context.arcade.dark), child: child);
    }
    if (flatColor != null) {
      return ColoredBox(color: flatColor!, child: child);
    }
    final bool compact = MediaQuery.sizeOf(context).width < 840;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            AppDesignTokens.isDark
                ? const Color(0xFF16181E)
                : const Color(0xFFF7F8FB),
            AppDesignTokens.isDark
                ? const Color(0xFF12141A)
                : const Color(0xFFF0F2F6),
            AppDesignTokens.softWhite,
          ],
        ),
      ),
      child: Stack(
        children: <Widget>[
          if (!compact) ...<Widget>[
            Positioned(
              left: -36,
              top: 88,
              child: _BackdropBubble(
                size: 160,
                color: AppDesignTokens.skyLight.withValues(alpha: 0.72),
              ),
            ),
            Positioned(
              right: 36,
              top: 112,
              child: _BackdropBubble(
                size: 92,
                color: AppDesignTokens.pinkLight.withValues(alpha: 0.6),
              ),
            ),
            Positioned(
              right: -18,
              bottom: 42,
              child: _BackdropBubble(
                size: 144,
                color: AppDesignTokens.purpleLight.withValues(alpha: 0.42),
              ),
            ),
          ],
          child,
        ],
      ),
    );
  }
}

class _BackdropBubble extends StatelessWidget {
  const _BackdropBubble({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
    );
  }
}
