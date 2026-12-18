import '../../shared/presentation/learning_motion.dart';
import '../../shared/audio/reward_preferences.dart';
import 'medal_art.dart';
import '../../shared/presentation/learning_palette.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../navigation/presentation/navigation_destination.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';
import '../domain/growth_badge_catalog.dart';
import 'growth_badge_controller.dart';
import 'growth_provider.dart';

/// Full badge wall — summary + grid + category pills (design `02_badge_wall`).
class GrowthBadgeWallScreen extends ConsumerStatefulWidget {
  const GrowthBadgeWallScreen({super.key});

  @override
  ConsumerState<GrowthBadgeWallScreen> createState() =>
      _GrowthBadgeWallScreenState();
}

class _GrowthBadgeWallScreenState extends ConsumerState<GrowthBadgeWallScreen> {
  GrowthBadgeCategory _category = GrowthBadgeCategory.stick;

  @override
  Widget build(BuildContext context) {
    final UserGrowth growth = ref.watch(userGrowthProvider);
    final GrowthBadgeUiState badgeState = ref.watch(
      growthBadgeControllerProvider,
    );
    final List<GrowthBadgeView> badges = badgeState.byCategory(_category);

    return PadScaffold(
      currentDestination: AppNavDestination.growth,
      backgroundColor: LearningPalette.canvas,
      topBar: PadTopBar(
        title: '成长勋章',
        description: '点亮勋章，看见坚持',
        leading: IconButton(
          tooltip: '返回',
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go(AppNavDestination.growth.route);
            }
          },
          icon: Icon(
            Icons.arrow_back_ios_new_rounded,
            color: LearningPalette.ink,
            size: 18,
          ),
        ),
      ),
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: _SummaryCard(
              litCount: badgeState.litCount,
              total: badgeState.badges.length,
              streakDays: growth.streakDays,
            ),
          ),
          Expanded(
            child: GridView.builder(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                mainAxisExtent: 149,
                mainAxisSpacing: 14,
                crossAxisSpacing: 12,
                childAspectRatio: 0.78,
              ),
              itemCount: badges.length,
              itemBuilder: (BuildContext context, int index) {
                final GrowthBadgeView badge = badges[index];
                return _WallBadgeTile(
                  badge: badge,
                  onTap: () => _showBadge(context, badge),
                );
              },
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: LearningPalette.panel,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: LearningPalette.line),
                ),
                child: Row(
                  children: <Widget>[
                    for (final GrowthBadgeCategory item
                        in GrowthBadgeCategory.values)
                      Expanded(
                        child: _CategoryPill(
                          category: item,
                          selected: _category == item,
                          onTap: () => setState(() => _category = item),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showBadge(BuildContext context, GrowthBadgeView badge) async {
    final quiet =
        RewardPreferences.reduced || MediaQuery.disableAnimationsOf(context);
    await Navigator.of(context).push(
      PageRouteBuilder<void>(
        opaque: false,
        barrierDismissible: true,
        barrierLabel: MaterialLocalizations.of(
          context,
        ).modalBarrierDismissLabel,
        barrierColor: Colors.black54,
        transitionDuration: quiet
            ? Duration.zero
            : LearningMotion.expand.duration,
        reverseTransitionDuration: quiet
            ? Duration.zero
            : LearningMotion.routeOut.duration,
        transitionsBuilder: (_, animation, __, child) =>
            FadeTransition(opacity: animation, child: child),
        pageBuilder: (ctx, _, __) {
          return SafeArea(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Material(
                color: LearningPalette.panel,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(20),
                ),
                child: SingleChildScrollView(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            _wallArt(badge, 104),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                badge.title,
                                style: TextStyle(
                                  color: LearningPalette.ink,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                            if (badge.unlocked)
                              Icon(
                                Icons.check_circle_rounded,
                                color: LearningPalette.accent,
                              ),
                          ],
                        ),
                        Align(
                          alignment: Alignment.centerRight,
                          child: CloseButton(
                            onPressed: () => Navigator.pop(ctx),
                          ),
                        ),
                        Text(
                          '获得条件：${badge.description}',
                          style: TextStyle(
                            color: LearningPalette.muted,
                            height: 1.45,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          badge.unlocked
                              ? '已点亮'
                              : '当前进度：${badge.progress}/${badge.target}',
                          style: TextStyle(
                            color: LearningPalette.ink,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (!badge.unlocked) ...<Widget>[
                          const SizedBox(height: 8),
                          Text(
                            '建议下一步：${badge.nextHint}',
                            style: TextStyle(
                              color: LearningPalette.muted,
                              height: 1.4,
                            ),
                          ),
                          const SizedBox(height: 16),
                          FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: LearningPalette.accent,
                              foregroundColor: LearningPalette.onAction,
                              minimumSize: const Size.fromHeight(46),
                            ),
                            onPressed: () {
                              Navigator.pop(ctx);
                              context.go(AppNavDestination.library.route);
                            },
                            child: const Text('去开始学习'),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.litCount,
    required this.total,
    required this.streakDays,
  });

  final int litCount;
  final int total;
  final int streakDays;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(
        color: LearningPalette.soft,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: LearningPalette.line),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text.rich(
                  TextSpan(
                    children: <InlineSpan>[
                      TextSpan(
                        text: '$litCount',
                        style: TextStyle(
                          color: LearningPalette.accent,
                          fontSize: 32,
                          fontWeight: FontWeight.w900,
                          height: 1,
                        ),
                      ),
                      TextSpan(
                        text: '/$total 勋章',
                        style: TextStyle(
                          color: LearningPalette.ink,
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: <Widget>[
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: LearningPalette.accent,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        '继续努力，解锁更多成长！',
                        style: TextStyle(
                          color: LearningPalette.muted,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Column(
            children: <Widget>[
              Icon(
                Icons.local_fire_department_rounded,
                color: LearningPalette.accent,
                size: 28,
              ),
              const SizedBox(height: 2),
              Text(
                '$streakDays',
                style: TextStyle(
                  color: LearningPalette.ink,
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                ),
              ),
              Text(
                '天 连续打卡',
                style: TextStyle(
                  color: LearningPalette.muted,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CategoryPill extends StatelessWidget {
  const _CategoryPill({
    required this.category,
    required this.selected,
    required this.onTap,
  });

  final GrowthBadgeCategory category;
  final bool selected;
  final VoidCallback onTap;

  IconData get _icon => switch (category) {
    GrowthBadgeCategory.stick => Icons.check_circle_outline_rounded,
    GrowthBadgeCategory.effort => Icons.schedule_rounded,
    GrowthBadgeCategory.harvest => Icons.menu_book_outlined,
    GrowthBadgeCategory.oral => Icons.mic_none_rounded,
  };

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? LearningPalette.accent : Colors.transparent,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                _icon,
                size: 16,
                color: selected
                    ? LearningPalette.onAction
                    : LearningPalette.muted,
              ),
              const SizedBox(height: 2),
              Text(
                category.labelCn,
                style: TextStyle(
                  color: selected
                      ? LearningPalette.onAction
                      : LearningPalette.muted,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Widget _wallArt(GrowthBadgeView badge, double size) {
  final art = MedalArt(badge, size: size);
  return RewardPreferences.reduced
      ? art
      : LearningHero(tag: ('medal', badge.id), child: art);
}

class _WallBadgeTile extends StatelessWidget {
  const _WallBadgeTile({required this.badge, required this.onTap});

  final GrowthBadgeView badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bool on = badge.unlocked;
    return Material(
      color: LearningPalette.panel,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        key: Key('growth-badge-${badge.title}'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Column(
          children: <Widget>[
            Expanded(
              child: AspectRatio(aspectRatio: 1, child: _wallArt(badge, 96)),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Flexible(
                  child: Text(
                    badge.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: LearningPalette.ink,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                if (on) ...<Widget>[
                  const SizedBox(width: 2),
                  Icon(
                    Icons.check_circle_rounded,
                    size: 12,
                    color: LearningPalette.accent,
                  ),
                ],
              ],
            ),
            const SizedBox(height: 2),
            Text(
              on ? badge.description : '未点亮',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: on ? LearningPalette.muted : LearningPalette.muted,
                fontSize: 10,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
