import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../navigation/presentation/navigation_destination.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';
import '../../shared/presentation/tab_switch_placeholder.dart';
import '../../words/presentation/favorite_word_book_screen.dart';
import '../domain/growth_badge_catalog.dart';
import '../domain/learning_milestone_progress.dart';
import 'growth_badge_controller.dart';
import 'growth_provider.dart';
import 'learning_milestone_provider.dart';
import 'six_skill_card.dart';

/// In-page tabs on `/growth` (情景记忆 / 成长可视化).
enum GrowthHubTab { scene, viz }

GrowthHubTab growthHubTabFromQuery(String? raw) {
  final String key = (raw ?? '').trim().toLowerCase();
  return switch (key) {
    'viz' || 'visual' || 'growth' || 'stats' || '可视化' => GrowthHubTab.viz,
    _ => GrowthHubTab.scene,
  };
}

String growthHubTabQuery(GrowthHubTab tab) =>
    tab == GrowthHubTab.viz ? 'viz' : 'scene';

class GrowthScreen extends ConsumerStatefulWidget {
  const GrowthScreen({super.key, this.tab = GrowthHubTab.scene});

  final GrowthHubTab tab;

  @override
  ConsumerState<GrowthScreen> createState() => _GrowthScreenState();
}

class _GrowthScreenState extends ConsumerState<GrowthScreen> {
  final GlobalKey _badgeKey = GlobalKey();
  bool _paintReady = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() => _paintReady = true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _openBadgesIfRequested();
      });
    });
  }

  void _openBadgesIfRequested() {
    try {
      final String? badges = GoRouterState.of(
        context,
      ).uri.queryParameters['badges'];
      if (badges == '1') {
        context.go('/growth/badges');
        return;
      }
    } catch (_) {
      // Tests may mount GrowthScreen without GoRouter.
    }
  }

  void _selectTab(GrowthHubTab tab) {
    if (tab == widget.tab) return;
    try {
      context.go('/growth?tab=${growthHubTabQuery(tab)}');
    } catch (_) {
      // Tests may mount without GoRouter; ignore URL sync.
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_paintReady) {
      return const TabSwitchPlaceholder(
        destination: AppNavDestination.growth,
        title: '成长',
      );
    }
    final UserGrowth growth = ref.watch(userGrowthProvider);
    final bool sceneTab = widget.tab == GrowthHubTab.scene;
    return PadScaffold(
      currentDestination: AppNavDestination.growth,
      backgroundColor: AppDesignTokens.softWhite,
      topBar: PadTopBar(
        title: '成长',
        description: sceneTab ? '视频 · 阅读 · 拍照 收藏可回原句' : '投入轨迹、收获与勋章；水平另算',
        leading: padSidebarRevealLeading(ref),
        actions: <Widget>[
          if (sceneTab)
            TextButton(
              onPressed: () => context.push('/phrases/library'),
              style: TextButton.styleFrom(
                foregroundColor: AppDesignTokens.textSecondary,
              ),
              child: const Text('短语库'),
            )
          else
            IconButton(
              tooltip: '分享打卡',
              onPressed: () => context.push(
                '/share/moments?kind=growth&heroTitle=${Uri.encodeComponent('今日成长轨迹')}&heroSubtitle=${Uri.encodeComponent('投入与收获已更新')}&words=${growth.totalSavedWords}&phrases=${growth.savedPhraseCount}',
              ),
              icon: Icon(
                Icons.ios_share_rounded,
                color: AppDesignTokens.textSecondary,
              ),
            ),
        ],
      ),
      body: Column(
        children: <Widget>[
          _GrowthHubTabBar(value: widget.tab, onChanged: _selectTab),
          Expanded(
            child: sceneTab
                ? const FavoriteWordBookScreen(embedded: true)
                : _GrowthVisualizationBody(badgeKey: _badgeKey),
          ),
        ],
      ),
    );
  }
}

class _GrowthHubTabBar extends StatelessWidget {
  const _GrowthHubTabBar({required this.value, required this.onChanged});

  final GrowthHubTab value;
  final ValueChanged<GrowthHubTab> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Row(
        children: <Widget>[
          Expanded(
            child: _GrowthTabButton(
              label: '情景记忆',
              selected: value == GrowthHubTab.scene,
              onTap: () => onChanged(GrowthHubTab.scene),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _GrowthTabButton(
              label: '成长可视化',
              selected: value == GrowthHubTab.viz,
              onTap: () => onChanged(GrowthHubTab.viz),
            ),
          ),
        ],
      ),
    );
  }
}

class _GrowthTabButton extends StatelessWidget {
  const _GrowthTabButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppDesignTokens.brandGreen : AppDesignTokens.appWhite,
      elevation: selected ? 2 : 0,
      shadowColor: const Color(0x33000000),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: selected
                ? null
                : Border.all(color: AppDesignTokens.borderGray),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: selected
                    ? AppDesignTokens.onAccent
                    : AppDesignTokens.textPrimary,
                fontWeight: FontWeight.w800,
                fontSize: 14,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GrowthVisualizationBody extends ConsumerWidget {
  const _GrowthVisualizationBody({required this.badgeKey});

  final GlobalKey badgeKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final UserGrowth growth = ref.watch(userGrowthProvider);
    final GrowthBadgeUiState badgeState = ref.watch(
      growthBadgeControllerProvider,
    );
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final bool compact = constraints.maxWidth < 760;
        final double horizontalPadding = compact ? 16 : 28;
        return ListView(
          padding: EdgeInsets.fromLTRB(
            horizontalPadding,
            8,
            horizontalPadding,
            40,
          ),
          children: <Widget>[
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    const SixSkillCard(),
                    const SizedBox(height: 14),
                    _WeekHero(growth: growth),
                    const SizedBox(height: 14),
                    _JourneyEntryCard(
                      onOpen: () => context.push('/growth/milestones'),
                    ),
                    const SizedBox(height: 14),
                    _PreferenceCard(shares: growth.moduleShares),
                    const SizedBox(height: 14),
                    _HarvestCard(growth: growth),
                    const SizedBox(height: 14),
                    KeyedSubtree(
                      key: badgeKey,
                      child: _BadgePreview(
                        litCount: badgeState.litCount,
                        total: badgeState.badges.length,
                        badges: badgeState.badges.take(5).toList(),
                        onOpenWall: () => context.push('/growth/badges'),
                      ),
                    ),
                    const SizedBox(height: 14),
                    _LevelGoalCard(
                      onSetGoal: () => context.push('/learning-goal'),
                    ),
                    const SizedBox(height: 14),
                    _StickinessStrip(growth: growth),
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: () =>
                          context.go(AppNavDestination.library.route),
                      child: Text(
                        growth.today.checkedIn ? '今日已点亮 · 继续学习' : '去学习',
                        style: TextStyle(
                          color: AppDesignTokens.brandGreen,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _JourneyEntryCard extends ConsumerWidget {
  const _JourneyEntryCard({required this.onOpen});

  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final LearningJourneySnapshot journey = ref.watch(learningJourneyProvider);
    final LearningMilestoneProgress? next = journey.nextMilestone;
    return Material(
      color: AppDesignTokens.appWhite,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onOpen,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppDesignTokens.borderGray),
          ),
          child: Row(
            children: <Widget>[
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: AppDesignTokens.softWhite,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppDesignTokens.borderGray),
                ),
                child: Icon(
                  Icons.flag_rounded,
                  color: AppDesignTokens.brandGreen,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '学习征程 · 千小时目标',
                      style: TextStyle(
                        color: AppDesignTokens.textPrimary,
                        fontWeight: FontWeight.w900,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      next == null
                          ? '已累计 ${journey.totalStudyHoursFloor}h · ${journey.totalStudyDays} 天'
                          : '下一站：${next.def.title}（${journey.totalStudyHoursFloor}h · ${journey.totalStudyDays} 天）',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppDesignTokens.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: AppDesignTokens.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.icon,
    required this.title,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Icon(icon, size: 18, color: AppDesignTokens.brandGreen),
        const SizedBox(width: 8),
        Text(
          title,
          style: TextStyle(
            color: AppDesignTokens.textPrimary,
            fontWeight: FontWeight.w900,
            fontSize: 16,
          ),
        ),
        const Spacer(),
        if (trailing != null) trailing!,
      ],
    );
  }
}

class _WeekHero extends StatelessWidget {
  const _WeekHero({required this.growth});

  final UserGrowth growth;

  @override
  Widget build(BuildContext context) {
    final int maxMinutes = growth.weekDays
        .map((GrowthDayMinutes d) => d.minutes)
        .fold<int>(60, (int a, int b) => a > b ? a : b);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppDesignTokens.borderGray),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          _SectionHeader(
            icon: Icons.schedule_rounded,
            title: '本周投入',
            trailing: Text(
              '7 天总计',
              style: TextStyle(
                color: AppDesignTokens.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Text(
                '${growth.weekTotalMinutes}',
                style: TextStyle(
                  color: AppDesignTokens.textPrimary,
                  fontSize: 42,
                  fontWeight: FontWeight.w900,
                  height: 1,
                ),
              ),
              const SizedBox(width: 6),
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  '分钟',
                  style: TextStyle(
                    color: AppDesignTokens.brandGreen,
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 120,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                SizedBox(
                  width: 28,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: <Widget>[
                      for (final int tick in <int>[
                        maxMinutes,
                        (maxMinutes / 2).round(),
                        0,
                      ])
                        Text(
                          '$tick',
                          style: TextStyle(
                            color: AppDesignTokens.textSecondary,
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: <Widget>[
                      for (final GrowthDayMinutes day in growth.weekDays)
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 3),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: <Widget>[
                                Expanded(
                                  child: Align(
                                    alignment: Alignment.bottomCenter,
                                    child: FractionallySizedBox(
                                      heightFactor: day.minutes <= 0
                                          ? 0.05
                                          : (day.minutes / maxMinutes).clamp(
                                              0.08,
                                              1.0,
                                            ),
                                      widthFactor: 1,
                                      child: DecoratedBox(
                                        decoration: BoxDecoration(
                                          color: day.minutes > 0
                                              ? AppDesignTokens.brandGreen
                                              : AppDesignTokens.softGray,
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  day.weekdayLabel,
                                  style: TextStyle(
                                    color: AppDesignTokens.textSecondary,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PreferenceCard extends StatelessWidget {
  const _PreferenceCard({required this.shares});

  final List<GrowthModuleShare> shares;

  IconData _iconFor(String label) => switch (label) {
    '视频' => Icons.play_circle_outline_rounded,
    '阅读' => Icons.menu_book_outlined,
    '背词' => Icons.checklist_rounded,
    _ => Icons.more_horiz_rounded,
  };

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppDesignTokens.borderGray),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const _SectionHeader(
            icon: Icons.pie_chart_outline_rounded,
            title: '学习偏好',
          ),
          const SizedBox(height: 14),
          for (final GrowthModuleShare share in shares) ...<Widget>[
            Row(
              children: <Widget>[
                Icon(
                  _iconFor(share.label),
                  size: 18,
                  color: AppDesignTokens.brandGreen,
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 36,
                  child: Text(
                    share.label,
                    style: TextStyle(
                      color: AppDesignTokens.textSecondary,
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                ),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      value: share.ratio.clamp(0.0, 1.0),
                      minHeight: 10,
                      backgroundColor: AppDesignTokens.softGray,
                      color: AppDesignTokens.brandGreen,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: 40,
                  child: Text(
                    '${(share.ratio * 100).round()}%',
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      color: AppDesignTokens.textPrimary,
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
          ],
        ],
      ),
    );
  }
}

class _HarvestCard extends StatelessWidget {
  const _HarvestCard({required this.growth});

  final UserGrowth growth;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppDesignTokens.borderGray),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const _SectionHeader(icon: Icons.emoji_events_outlined, title: '收获'),
          const SizedBox(height: 14),
          Row(
            children: <Widget>[
              Expanded(
                child: _HarvestStat(
                  icon: Icons.menu_book_outlined,
                  value: '${growth.totalSavedWords}',
                  label: '学会单词',
                ),
              ),
              Container(
                width: 1,
                height: 48,
                color: AppDesignTokens.borderGray,
              ),
              Expanded(
                child: _HarvestStat(
                  icon: Icons.chrome_reader_mode_outlined,
                  value: '${growth.totalArticlesRead}',
                  label: '读文章',
                ),
              ),
              Container(
                width: 1,
                height: 48,
                color: AppDesignTokens.borderGray,
              ),
              Expanded(
                child: _HarvestStat(
                  icon: Icons.local_fire_department_rounded,
                  value: '${growth.streakDays}',
                  label: '连续打卡',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HarvestStat extends StatelessWidget {
  const _HarvestStat({
    required this.icon,
    required this.value,
    required this.label,
  });

  final IconData icon;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        Icon(icon, size: 18, color: AppDesignTokens.brandGreen),
        const SizedBox(height: 6),
        Text(
          value,
          style: TextStyle(
            color: AppDesignTokens.textPrimary,
            fontSize: 22,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: TextStyle(
            color: AppDesignTokens.textSecondary,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _BadgePreview extends StatelessWidget {
  const _BadgePreview({
    required this.litCount,
    required this.total,
    required this.badges,
    required this.onOpenWall,
  });

  final int litCount;
  final int total;
  final List<GrowthBadgeView> badges;
  final VoidCallback onOpenWall;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppDesignTokens.borderGray),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          _SectionHeader(
            icon: Icons.military_tech_outlined,
            title: '勋章',
            trailing: TextButton(
              onPressed: onOpenWall,
              style: TextButton.styleFrom(
                foregroundColor: AppDesignTokens.brandGreen,
                padding: EdgeInsets.zero,
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                '已点亮 $litCount/$total ›',
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              for (final GrowthBadgeView badge in badges)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: _PreviewBadge(badge: badge, onTap: onOpenWall),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PreviewBadge extends StatelessWidget {
  const _PreviewBadge({required this.badge, required this.onTap});

  final GrowthBadgeView badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bool on = badge.unlocked;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(40),
      child: Column(
        children: <Widget>[
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: on
                  ? AppDesignTokens.successSoft
                  : AppDesignTokens.softGray,
              border: Border.all(
                color: on
                    ? AppDesignTokens.brandGreen
                    : AppDesignTokens.borderGray,
                width: on ? 2 : 1,
              ),
              boxShadow: on
                  ? <BoxShadow>[
                      BoxShadow(
                        color: AppDesignTokens.brandGreen.withValues(
                          alpha: 0.28,
                        ),
                        blurRadius: 12,
                      ),
                    ]
                  : null,
            ),
            child: Icon(
              on ? badge.icon : Icons.lock_outline_rounded,
              color: on
                  ? AppDesignTokens.brandGreen
                  : AppDesignTokens.textSecondary,
              size: 24,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            on ? badge.title : '未点亮',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: on
                  ? AppDesignTokens.textPrimary
                  : AppDesignTokens.textSecondary,
              fontSize: 10,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _LevelGoalCard extends StatelessWidget {
  const _LevelGoalCard({required this.onSetGoal});

  final VoidCallback onSetGoal;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppDesignTokens.borderGray),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const _SectionHeader(icon: Icons.bar_chart_rounded, title: '水平'),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
            decoration: BoxDecoration(
              color: AppDesignTokens.softGray,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: <Widget>[
                Icon(Icons.flag_outlined, color: AppDesignTokens.brandGreen),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '设定学习目标',
                        style: TextStyle(
                          color: AppDesignTokens.textPrimary,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '明确目标，持续进步',
                        style: TextStyle(
                          color: AppDesignTokens.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                FilledButton.icon(
                  onPressed: onSetGoal,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppDesignTokens.brandGreen,
                    foregroundColor: AppDesignTokens.onAccent,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('设定'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StickinessStrip extends StatelessWidget {
  const _StickinessStrip({required this.growth});

  final UserGrowth growth;

  @override
  Widget build(BuildContext context) {
    final GrowthLevelProfile profile = growthLevelProfile(growth.level);
    final String xpLabel = growth.hasReachedTopLevel
        ? '累计 XP ${growth.experience}'
        : '${growth.currentXP} / ${growth.nextLevelXP} XP';
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppDesignTokens.borderGray),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                Icons.hexagon_outlined,
                color: AppDesignTokens.brandGreen,
                size: 20,
              ),
              const SizedBox(width: 8),
              Text(
                '坚持等级 Lv ${growth.level}',
                style: TextStyle(
                  color: AppDesignTokens.textPrimary,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const Spacer(),
              Text(
                profile.title,
                style: TextStyle(
                  color: AppDesignTokens.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: growth.levelProgress.clamp(0.0, 1.0),
              minHeight: 8,
              backgroundColor: AppDesignTokens.softGray,
              color: AppDesignTokens.brandGreen,
            ),
          ),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerRight,
            child: Text(
              xpLabel,
              style: TextStyle(
                color: AppDesignTokens.textSecondary,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
