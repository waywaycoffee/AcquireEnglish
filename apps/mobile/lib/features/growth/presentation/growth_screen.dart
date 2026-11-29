import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../learner_model/presentation/skill_progress_panel.dart';
import '../../navigation/presentation/navigation_destination.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';
import '../../shared/presentation/tab_switch_placeholder.dart';
import '../domain/growth_badge_catalog.dart';
import 'growth_badge_controller.dart';
import 'growth_provider.dart';

class GrowthScreen extends ConsumerStatefulWidget {
  const GrowthScreen({super.key});

  @override
  ConsumerState<GrowthScreen> createState() => _GrowthScreenState();
}

class _GrowthScreenState extends ConsumerState<GrowthScreen> {
  GrowthBadgeCategory? _category;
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
        _scrollBadgesIntoView();
      });
    });
  }

  void _scrollBadgesIntoView() {
      try {
        final String? badges =
            GoRouterState.of(context).uri.queryParameters['badges'];
        if (badges != '1') return;
        final BuildContext? target = _badgeKey.currentContext;
        if (target != null) {
          Scrollable.ensureVisible(
            target,
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOut,
          );
        }
      } catch (_) {
        // Tests may mount GrowthScreen without GoRouter.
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
    final GrowthBadgeUiState badgeState =
        ref.watch(growthBadgeControllerProvider);
    return PadScaffold(
      currentDestination: AppNavDestination.growth,
      topBar: PadTopBar(
        title: '成长',
        description: '看投入与收获，水平另算',
        actions: <Widget>[
          IconButton(
            tooltip: '分享打卡',
            onPressed: () => context.push(
              '/share/moments?kind=growth&title=${Uri.encodeComponent('今日成长')}&detail=${Uri.encodeComponent('投入轨迹已更新')}',
            ),
            icon: Icon(
              Icons.ios_share_rounded,
              color: AppDesignTokens.textSecondary,
            ),
          ),
        ],
      ),
      body: LayoutBuilder(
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
                      _WeekHero(growth: growth),
                      const SizedBox(height: 16),
                      _PreferenceCard(shares: growth.moduleShares),
                      const SizedBox(height: 16),
                      _VocabMasteryCard(growth: growth),
                      const SizedBox(height: 16),
                      _HarvestRow(growth: growth),
                      const SizedBox(height: 16),
                      KeyedSubtree(
                        key: _badgeKey,
                        child: _BadgeWall(
                          litCount: badgeState.litCount,
                          total: badgeState.badges.length,
                          category: _category,
                          badges: _category == null
                              ? badgeState.badges
                              : badgeState.byCategory(_category!),
                          onCategory: (GrowthBadgeCategory? value) {
                            setState(() => _category = value);
                          },
                        ),
                      ),
                      const SizedBox(height: 20),
                      const SkillProgressPanel(),
                      const SizedBox(height: 16),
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
      ),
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
        .fold<int>(1, (int a, int b) => a > b ? a : b);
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
          Text(
            '本周投入',
            style: TextStyle(
              color: AppDesignTokens.textSecondary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Text(
                '${growth.weekTotalMinutes}',
                style: TextStyle(
                  color: AppDesignTokens.textPrimary,
                  fontSize: 40,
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
              const Spacer(),
              Text(
                '累计 ${growth.totalStudyMinutes} 分钟',
                style: TextStyle(
                  color: AppDesignTokens.textSecondary,
                  fontSize: 12,
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          SizedBox(
            height: 96,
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
                                heightFactor: (day.minutes / maxMinutes)
                                    .clamp(0.06, 1.0),
                                widthFactor: 1,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: day.minutes > 0
                                        ? AppDesignTokens.brandGreen
                                        : AppDesignTokens.softGray,
                                    borderRadius: BorderRadius.circular(8),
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
    );
  }
}

class _PreferenceCard extends StatelessWidget {
  const _PreferenceCard({required this.shares});

  final List<GrowthModuleShare> shares;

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
          Text(
            '学习偏好',
            style: TextStyle(
              color: AppDesignTokens.textPrimary,
              fontWeight: FontWeight.w900,
              fontSize: 16,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '按模块分钟占比，不代表英语水平',
            style: TextStyle(
              color: AppDesignTokens.textSecondary,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 12),
          for (final GrowthModuleShare share in shares) ...<Widget>[
            Row(
              children: <Widget>[
                SizedBox(
                  width: 40,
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
                      minHeight: 8,
                      backgroundColor: AppDesignTokens.softGray,
                      color: AppDesignTokens.brandGreen,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: 52,
                  child: Text(
                    '${share.minutes}分',
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      color: AppDesignTokens.textPrimary,
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
          ],
        ],
      ),
    );
  }
}

class _VocabMasteryCard extends StatelessWidget {
  const _VocabMasteryCard({required this.growth});

  final UserGrowth growth;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppDesignTokens.borderGray),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            '词汇掌握',
            style: TextStyle(
              color: AppDesignTokens.textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Expanded(
                child: _StatTile(
                  label: '主动词汇',
                  value: '${growth.activeVocabCount}',
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _StatTile(
                  label: '被动词汇',
                  value: '${growth.passiveVocabCount}',
                ),
              ),
            ],
          ),
          if (growth.thoroughMasteredCount > 0) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              '深度掌握 ${growth.thoroughMasteredCount} 词',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppDesignTokens.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _HarvestRow extends StatelessWidget {
  const _HarvestRow({required this.growth});

  final UserGrowth growth;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Expanded(
          child: _StatTile(
            label: '学会单词',
            value: '${growth.totalSavedWords}',
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _StatTile(
            label: '读了文章',
            value: '${growth.totalArticlesRead}',
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _StatTile(
            label: '连续打卡',
            value: '${growth.streakDays}',
          ),
        ),
      ],
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppDesignTokens.borderGray),
      ),
      child: Column(
        children: <Widget>[
          Text(
            value,
            style: TextStyle(
              color: AppDesignTokens.brandGreen,
              fontSize: 22,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: TextStyle(
              color: AppDesignTokens.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _BadgeWall extends StatelessWidget {
  const _BadgeWall({
    required this.litCount,
    required this.total,
    required this.category,
    required this.badges,
    required this.onCategory,
  });

  final int litCount;
  final int total;
  final GrowthBadgeCategory? category;
  final List<GrowthBadgeView> badges;
  final ValueChanged<GrowthBadgeCategory?> onCategory;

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
          Row(
            children: <Widget>[
              Text(
                '成长勋章',
                style: TextStyle(
                  color: AppDesignTokens.textPrimary,
                  fontWeight: FontWeight.w900,
                  fontSize: 16,
                ),
              ),
              const Spacer(),
              Text(
                '已点亮 $litCount/$total',
                style: TextStyle(
                  color: AppDesignTokens.brandGreen,
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: <Widget>[
                _CategoryChip(
                  label: '全部',
                  selected: category == null,
                  onTap: () => onCategory(null),
                ),
                for (final GrowthBadgeCategory item in GrowthBadgeCategory.values)
                  Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: _CategoryChip(
                      label: item.labelCn,
                      selected: category == item,
                      onTap: () => onCategory(item),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: <Widget>[
              for (final GrowthBadgeView badge in badges)
                _BadgeChip(
                  badge: badge,
                  onTap: () => _showBadge(context, badge),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _showBadge(BuildContext context, GrowthBadgeView badge) async {
    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        backgroundColor: AppDesignTokens.appWhite,
        title: Text(
          badge.title,
          style: TextStyle(color: AppDesignTokens.textPrimary),
        ),
        content: Text(
          '获得条件：${badge.description}\n'
          '当前进度：${badge.progress}/${badge.target}\n'
          '建议下一步：${badge.nextHint}',
          style: TextStyle(
            color: AppDesignTokens.textSecondary,
            height: 1.45,
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('知道了'),
          ),
          if (!badge.unlocked)
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppDesignTokens.brandGreen,
                foregroundColor: AppDesignTokens.onAccent,
              ),
              onPressed: () {
                Navigator.pop(ctx);
                context.go(AppNavDestination.library.route);
              },
              child: const Text('去开始学习'),
            ),
        ],
      ),
    );
  }
}

class _CategoryChip extends StatelessWidget {
  const _CategoryChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return FilterChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
      selectedColor: AppDesignTokens.selectedSurface,
      checkmarkColor: AppDesignTokens.brandGreen,
      labelStyle: TextStyle(
        color: selected
            ? AppDesignTokens.brandGreen
            : AppDesignTokens.textSecondary,
        fontWeight: FontWeight.w700,
        fontSize: 12,
      ),
      backgroundColor: AppDesignTokens.softGray,
      side: BorderSide(
        color: selected
            ? AppDesignTokens.brandGreen
            : AppDesignTokens.borderGray,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
    );
  }
}

class _BadgeChip extends StatelessWidget {
  const _BadgeChip({required this.badge, required this.onTap});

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
        borderRadius: BorderRadius.circular(14),
        child: Ink(
          width: 84,
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
          decoration: BoxDecoration(
            color: on ? AppDesignTokens.successSoft : AppDesignTokens.softGray,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: on
                  ? AppDesignTokens.brandGreen.withValues(alpha: 0.45)
                  : AppDesignTokens.borderGray,
            ),
            boxShadow: on
                ? <BoxShadow>[
                    BoxShadow(
                      color: AppDesignTokens.brandGreen.withValues(alpha: 0.22),
                      blurRadius: 12,
                    ),
                  ]
                : null,
          ),
          child: Column(
            children: <Widget>[
              Icon(
                on ? badge.icon : Icons.lock_outline_rounded,
                color: on
                    ? AppDesignTokens.brandGreen
                    : AppDesignTokens.textSecondary,
                size: 24,
              ),
              const SizedBox(height: 6),
              Text(
                badge.title,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: on
                      ? AppDesignTokens.textPrimary
                      : AppDesignTokens.textSecondary,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  height: 1.15,
                ),
              ),
              const SizedBox(height: 4),
              if (on)
                Icon(
                  Icons.check_circle_rounded,
                  size: 14,
                  color: AppDesignTokens.brandGreen,
                )
              else ...<Widget>[
                Text(
                  '${badge.progress}/${badge.target}',
                  style: TextStyle(
                    color: AppDesignTokens.textSecondary,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: badge.target == 0
                        ? 0
                        : badge.progress / badge.target,
                    minHeight: 4,
                    backgroundColor: AppDesignTokens.borderGray,
                    color: AppDesignTokens.brandGreen,
                  ),
                ),
              ],
            ],
          ),
        ),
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
          const SizedBox(height: 4),
          Text(
            '投入里程碑，不代表认词 / 听力 / 阅读水平',
            style: TextStyle(
              color: AppDesignTokens.textSecondary,
              fontSize: 11,
            ),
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
          Text(
            growth.hasReachedTopLevel
                ? '已满级 · 累计 XP ${growth.experience}'
                : '本级 ${growth.currentXP}/${growth.nextLevelXP} XP',
            style: TextStyle(
              color: AppDesignTokens.textSecondary,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
