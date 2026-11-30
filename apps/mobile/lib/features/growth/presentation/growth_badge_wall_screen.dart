import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../navigation/presentation/navigation_destination.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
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
    final GrowthBadgeUiState badgeState =
        ref.watch(growthBadgeControllerProvider);
    final List<GrowthBadgeView> badges = badgeState.byCategory(_category);

    return PadScaffold(
      currentDestination: AppNavDestination.growth,
      backgroundColor: AppDesignTokens.softWhite,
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
            color: AppDesignTokens.textPrimary,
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
                  color: AppDesignTokens.appWhite,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: AppDesignTokens.borderGray),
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
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppDesignTokens.appWhite,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (BuildContext ctx) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Icon(
                    badge.unlocked ? badge.icon : Icons.lock_outline_rounded,
                    color: badge.unlocked
                        ? AppDesignTokens.brandGreen
                        : AppDesignTokens.textSecondary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      badge.title,
                      style: TextStyle(
                        color: AppDesignTokens.textPrimary,
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  if (badge.unlocked)
                    Icon(
                      Icons.check_circle_rounded,
                      color: AppDesignTokens.brandGreen,
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                '获得条件：${badge.description}',
                style: TextStyle(
                  color: AppDesignTokens.textSecondary,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                badge.unlocked
                    ? '已点亮'
                    : '当前进度：${badge.progress}/${badge.target}',
                style: TextStyle(
                  color: AppDesignTokens.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (!badge.unlocked) ...<Widget>[
                const SizedBox(height: 8),
                Text(
                  '建议下一步：${badge.nextHint}',
                  style: TextStyle(
                    color: AppDesignTokens.textSecondary,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppDesignTokens.brandGreen,
                    foregroundColor: AppDesignTokens.onAccent,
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
        );
      },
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
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppDesignTokens.borderGray),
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
                          color: AppDesignTokens.brandGreen,
                          fontSize: 32,
                          fontWeight: FontWeight.w900,
                          height: 1,
                        ),
                      ),
                      TextSpan(
                        text: '/$total 勋章',
                        style: TextStyle(
                          color: AppDesignTokens.textPrimary,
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
                        color: AppDesignTokens.brandGreen,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        '继续努力，解锁更多成长！',
                        style: TextStyle(
                          color: AppDesignTokens.textSecondary,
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
                color: AppDesignTokens.brandGreen,
                size: 28,
              ),
              const SizedBox(height: 2),
              Text(
                '$streakDays',
                style: TextStyle(
                  color: AppDesignTokens.textPrimary,
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                ),
              ),
              Text(
                '天 连续打卡',
                style: TextStyle(
                  color: AppDesignTokens.textSecondary,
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
      color: selected
          ? AppDesignTokens.brandGreen
          : Colors.transparent,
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
                    ? AppDesignTokens.onAccent
                    : AppDesignTokens.textSecondary,
              ),
              const SizedBox(height: 2),
              Text(
                category.labelCn,
                style: TextStyle(
                  color: selected
                      ? AppDesignTokens.onAccent
                      : AppDesignTokens.textSecondary,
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

class _WallBadgeTile extends StatelessWidget {
  const _WallBadgeTile({required this.badge, required this.onTap});

  final GrowthBadgeView badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bool on = badge.unlocked;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: Key('growth-badge-${badge.title}'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Column(
          children: <Widget>[
            Expanded(
              child: AspectRatio(
                aspectRatio: 1,
                child: Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: on
                        ? AppDesignTokens.successSoft
                        : AppDesignTokens.softGray,
                    border: Border.all(
                      color: on
                          ? AppDesignTokens.brandGreen
                          : AppDesignTokens.borderGray,
                      width: on ? 2.5 : 1.2,
                    ),
                    boxShadow: on
                        ? <BoxShadow>[
                            BoxShadow(
                              color: AppDesignTokens.brandGreen
                                  .withValues(alpha: 0.35),
                              blurRadius: 16,
                              spreadRadius: 1,
                            ),
                          ]
                        : null,
                  ),
                  child: Icon(
                    on ? badge.icon : Icons.lock_outline_rounded,
                    size: 34,
                    color: on
                        ? AppDesignTokens.brandGreen
                        : AppDesignTokens.textSecondary,
                  ),
                ),
              ),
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
                      color: AppDesignTokens.textPrimary,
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
                    color: AppDesignTokens.brandGreen,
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
                color: on
                    ? AppDesignTokens.textSecondary
                    : AppDesignTokens.textSecondary,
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
