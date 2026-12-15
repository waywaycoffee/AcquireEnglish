import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../authentication/presentation/account_storage.dart';
import '../../daily_path/data/today_journey_store.dart';
import '../../digital_human/data/digital_human_catalog.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../data/companion_teach_queue_store.dart';
import '../domain/companion_teach_policy.dart';
import '../../shared/presentation/global_back_bubble.dart';
import 'page_companion.dart';
import 'companion_ball_controller.dart';
import 'companion_jingjiang_batch.dart';
import 'companion_proactive_teach.dart';
import 'immersive_tutor_launch.dart';

/// Where this orb instance is hosted.
enum CompanionBallSurface {
  /// Legacy [PadScaffold] stack host (unused — ball is app-shell only).
  padScaffold,

  /// Single [MyApp] builder host for all routes.
  appShell,
}

/// System companion floating ball (伴读表情): drag + long-press/tap menu.
class CompanionDigitalHumanBall extends ConsumerStatefulWidget {
  const CompanionDigitalHumanBall({
    required this.router,
    this.surface = CompanionBallSurface.appShell,
    super.key,
  });

  final GoRouter router;
  final CompanionBallSurface surface;

  /// Routes that historically lacked [PadScaffold] (kept for call-site compat).
  static bool needsAppShellHost(String path) {
    final String p = path.trim();
    if (p.startsWith('/episodes/')) return true;
    if (p.startsWith('/ear-grind/play')) return true;
    if (p.startsWith('/ai-tutor/session')) return true;
    return false;
  }

  @override
  ConsumerState<CompanionDigitalHumanBall> createState() => _BallState();
}

class _BallState extends ConsumerState<CompanionDigitalHumanBall> {
  @override
  void initState() {
    super.initState();
    widget.router.routerDelegate.addListener(_routeChanged);
    appRouteStackProbe.ticks.addListener(_routeChanged);
    _routeChanged();
  }

  @override
  void didUpdateWidget(CompanionDigitalHumanBall oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.router != widget.router) {
      oldWidget.router.routerDelegate.removeListener(_routeChanged);
      widget.router.routerDelegate.addListener(_routeChanged);
    }
  }

  bool _opening = false;

  Future<void> _openPractice(PageRoute<dynamic> route) async {
    final BuildContext? page = route.subtreeContext;
    if (_opening || page == null || !route.isCurrent) return;
    _opening = true;
    try {
      await showPageCompanion(page);
    } finally {
      _opening = false;
    }
  }

  void _routeChanged() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    widget.router.routerDelegate.removeListener(_routeChanged);
    appRouteStackProbe.ticks.removeListener(_routeChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final CompanionBallState ball = ref.watch(companionBallProvider);
    if (!ball.hydrated || !ball.enabled) {
      return const SizedBox.shrink();
    }

    final PageRoute<dynamic>? route = appRouteStackProbe.currentPage;
    final String path = widget.router.routerDelegate.currentConfiguration.uri.path;
    if (widget.surface != CompanionBallSurface.appShell || route == null ||
        route.settings.name == '/companion/practice' ||
        MediaQuery.viewInsetsOf(context).bottom > 0) {
      return const SizedBox.shrink();
    }

    if (!ref.read(companionBallProvider.notifier).shouldShowForRoute(path)) {
      return const SizedBox.shrink();
    }

    final DigitalHumanPersona persona = digitalHumanById(
      ref.watch(
        learningSettingsProvider.select(
          (LearningSettingsState s) => s.digitalHumanId,
        ),
      ),
    );
    final double bottomInset = MediaQuery.paddingOf(context).bottom;
    final Size size = MediaQuery.sizeOf(context);

    final bool jingjiangReady;
    final int pendingCount;
    if (ball.mode.isJingjiang) {
      final String account = ref.watch(studyAccountProvider);
      final CompanionTeachQueueStore teachQueue =
          CompanionTeachQueueStore.forAccount(account);
      final TodayStudyPlan plan =
          TodayJourneyStore(account, DateTime.now()).studyPlan;
      jingjiangReady = teachQueue.shouldPromptBatch(plan);
      pendingCount = ball.pendingTeachQueue.isNotEmpty
          ? ball.pendingTeachQueue.length
          : teachQueue.length;
    } else {
      jingjiangReady = false;
      pendingCount = 0;
    }

    return Positioned(
      right: ball.offset.dx.clamp(8.0, size.width - 72),
      bottom: (ball.offset.dy + bottomInset).clamp(72.0, size.height - 96),
      child: _CompanionOrb(
        persona: persona,
        mode: ball.mode,
        pendingCount: pendingCount,
        batchReady: jingjiangReady,
        onPan: (Offset delta) {
          final Offset next = Offset(
            (ball.offset.dx - delta.dx).clamp(8.0, 280.0),
            (ball.offset.dy - delta.dy).clamp(72.0, 640.0),
          );
          unawaitedOffset(ref, next);
        },
        onOpenMenu: () {
          final BuildContext? page = route.subtreeContext;
          if (page != null) unawaited(_openMenu(page, ref));
        },
        onTap: () => unawaited(_openPractice(route)),
      ),
    );
  }

  void unawaitedOffset(WidgetRef ref, Offset next) {
    ref.read(companionBallProvider.notifier).setOffset(next);
  }

  Future<void> _openBanxueTeach(BuildContext context, WidgetRef ref) async {
    final CompanionMediaHostRegistry host =
        ref.read(companionMediaHostRegistryProvider);
    final bool hasHost =
        host.currentVideoLaunch != null || host.currentReadingLaunch != null;
    final CompanionTeachSessionResult? result =
        await openBanxueTeachFromRegisteredHost(context, ref);
    if (!context.mounted) return;
    if (result != null || hasHost) return;
    // No registered video/reading host — teach from remembered focus.
    final CompanionFocusContext focus = ref.read(companionBallProvider).focus;
    if (focus.hasMaterial && focus.excerpt.trim().isNotEmpty) {
      await showImmersiveTutorSheet(
        context,
        launch: ImmersiveTutorLaunchContext(
          contextExcerpt: focus.excerpt,
          contextPassage:
              focus.passage.trim().isNotEmpty ? focus.passage : focus.excerpt,
          materialId: focus.materialId,
          materialType: focus.materialType.isNotEmpty
              ? focus.materialType
              : 'episode',
          timedMediaId: focus.materialId,
          timeSeconds: focus.timeSeconds,
        ),
        proactiveTeach: true,
        explainPrompt: kBanxueExplainPrompt,
      );
      return;
    }
    await _openMenu(context, ref);
  }

  Future<void> _openMenu(BuildContext context, WidgetRef ref) async {
    final CompanionTeachPolicy current =
        ref.read(companionBallProvider).mode;
    final String? action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: AppDesignTokens.appWhite,
      showDragHandle: true,
      builder: (BuildContext ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
            child: SingleChildScrollView(child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  '伴读',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: AppDesignTokens.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '轻点头像学习当前内容，长按管理伴读模式',
                  style: TextStyle(
                    fontSize: 13,
                    color: AppDesignTokens.textSecondary,
                  ),
                ),
                const SizedBox(height: 12),
                if (current.shouldProactiveTeach)
                  ListTile(title: const Text('讲解当前素材'),
                    onTap: () => Navigator.pop(ctx, 'teach')),
                if (current.isJingjiang)
                  ListTile(title: const Text('查看今日精讲'),
                    onTap: () => Navigator.pop(ctx, 'batch')),
                _ModeTile(
                  icon: Icons.school_rounded,
                  title: '伴学模式',
                  subtitle: '主动暂停讲解要点，说「懂了」就继续看',
                  selected: current == CompanionTeachPolicy.banxue,
                  onTap: () => Navigator.pop(ctx, 'banxue'),
                ),
                _ModeTile(
                  icon: Icons.auto_stories_rounded,
                  title: '精讲模式',
                  subtitle: '先默默记下，学完今日任务后再集中讲',
                  selected: current == CompanionTeachPolicy.jingjiang,
                  onTap: () => Navigator.pop(ctx, 'jingjiang'),
                ),
                _ModeTile(
                  icon: Icons.psychology_alt_rounded,
                  title: '随时问',
                  subtitle: '打开伴读问答 / 素材选择',
                  selected: false,
                  onTap: () => Navigator.pop(ctx, 'ask'),
                ),
                _ModeTile(
                  icon: Icons.visibility_off_outlined,
                  title: '关闭',
                  subtitle: '隐藏伴读悬浮球',
                  selected: false,
                  onTap: () => Navigator.pop(ctx, 'off'),
                ),
              ],
            )),
          ),
        );
      },
    );
    if (!context.mounted || action == null) return;
    final CompanionBallController ctrl =
        ref.read(companionBallProvider.notifier);
    switch (action) {
      case 'banxue':
        await ctrl.setMode(CompanionTeachPolicy.banxue);
      case 'jingjiang':
        await ctrl.setMode(CompanionTeachPolicy.jingjiang);
      case 'teach':
        await _openBanxueTeach(context, ref);
      case 'batch':
        await offerJingjiangBatchIfReady(context, ref);
      case 'off':
        await ctrl.setMode(CompanionTeachPolicy.off);
        await ctrl.setEnabled(false);
      case 'ask':
        final CompanionFocusContext focus = ref.read(companionBallProvider).focus;
        if (focus.hasMaterial) {
          final String q = <String>[
            'mode=ask',
            'companion=ask_anytime',
            'material=${Uri.encodeComponent(focus.materialId)}',
            if (focus.materialType.isNotEmpty)
              'type=${Uri.encodeComponent(focus.materialType)}',
            if (focus.excerpt.trim().isNotEmpty)
              'excerpt=${Uri.encodeComponent(focus.excerpt.trim())}',
          ].join('&');
          await context.push('/ai-tutor/session?$q');
        } else {
          await context.push('/ai-tutor');
        }
    }
  }
}

class _CompanionOrb extends StatelessWidget {
  const _CompanionOrb({
    required this.persona,
    required this.mode,
    required this.onPan,
    required this.onOpenMenu,
    required this.onTap,
    this.pendingCount = 0,
    this.batchReady = false,
  });

  final DigitalHumanPersona persona;
  final CompanionTeachPolicy mode;
  final ValueChanged<Offset> onPan;
  final VoidCallback onOpenMenu;
  final VoidCallback onTap;
  final int pendingCount;
  final bool batchReady;

  @override
  Widget build(BuildContext context) {
    final String badge = batchReady
        ? '可讲'
        : switch (mode) {
            CompanionTeachPolicy.banxue => '伴学',
            CompanionTeachPolicy.jingjiang =>
              pendingCount > 0 ? '$pendingCount' : '精讲',
            CompanionTeachPolicy.off => '伴读',
          };

    return GestureDetector(
      onPanUpdate: (DragUpdateDetails d) => onPan(d.delta),
      onTap: onTap,
      onLongPress: onOpenMenu,
      child: Material(
        color: Colors.transparent,
        elevation: 8,
        shadowColor: Colors.black54,
        shape: const CircleBorder(),
        child: Container(
          width: 64,
          height: 64,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: (batchReady
                      ? AppDesignTokens.primaryBlue
                      : AppDesignTokens.brandGreen)
                  .withValues(alpha: 0.95),
              width: 2.5,
            ),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: AppDesignTokens.brandGreenDark.withValues(alpha: 0.35),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              ColoredBox(
                color: AppDesignTokens.brandGreenDark,
                // Still portrait only — decoding the 900² motion atlas for a
                // 64px orb competed with home ListView raster during scroll.
                child: Image.asset(
                  persona.assetPath,
                  fit: BoxFit.cover,
                  filterQuality: FilterQuality.low,
                  gaplessPlayback: true,
                  cacheWidth: 192,
                  cacheHeight: 192,
                  errorBuilder: (_, __, ___) => Center(
                    child: Text(
                      persona.displayName.isNotEmpty
                          ? persona.displayName[0]
                          : '?',
                      style: TextStyle(
                        color: AppDesignTokens.onAccent,
                        fontWeight: FontWeight.w800,
                        fontSize: 22,
                      ),
                    ),
                  ),
                ),
              ),
              if (badge.isNotEmpty)
                Align(
                  alignment: Alignment.bottomCenter,
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.only(bottom: 3, top: 2),
                    color: Colors.black.withValues(alpha: 0.5),
                    child: Text(
                      badge,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        height: 1.1,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ModeTile extends StatelessWidget {
  const _ModeTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(
        icon,
        color: selected
            ? AppDesignTokens.brandGreen
            : AppDesignTokens.primaryBlue,
      ),
      title: Text(
        title,
        style: TextStyle(
          color: AppDesignTokens.textPrimary,
          fontWeight: selected ? FontWeight.w800 : FontWeight.w700,
        ),
      ),
      subtitle: Text(
        subtitle,
        style: TextStyle(color: AppDesignTokens.textSecondary),
      ),
      trailing: selected
          ? Icon(Icons.check_circle_rounded, color: AppDesignTokens.brandGreen)
          : null,
      onTap: onTap,
    );
  }
}
