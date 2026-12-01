import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../navigation/presentation/navigation_destination.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';
import '../domain/learning_milestone_catalog.dart';
import '../domain/learning_milestone_progress.dart';
import 'learning_milestone_provider.dart';

/// Visual long-horizon milestones: days / study hours / listen / vocab book.
class LearningJourneyScreen extends ConsumerWidget {
  const LearningJourneyScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final LearningJourneySnapshot journey = ref.watch(learningJourneyProvider);
    final LearningMilestoneProgress? next = journey.nextMilestone;

    return PadScaffold(
      currentDestination: AppNavDestination.growth,
      backgroundColor: AppDesignTokens.softWhite,
      topBar: PadTopBar(
        title: '学习征程',
        description: '天 · 学时 · 视听 · 词书',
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
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: <Widget>[
          _HeroCard(journey: journey, next: next),
          const SizedBox(height: 16),
          if (journey.book != null) ...<Widget>[
            _BookCard(book: journey.book!),
            const SizedBox(height: 16),
          ],
          for (final LearningMilestoneTrack track
              in LearningMilestoneTrack.values) ...<Widget>[
            _TrackSection(
              track: track,
              items: journey.track(track),
            ),
            const SizedBox(height: 14),
          ],
          SafeArea(top: false, child: const SizedBox(height: 8)),
        ],
      ),
    );
  }
}

class _HeroCard extends StatelessWidget {
  const _HeroCard({required this.journey, required this.next});

  final LearningJourneySnapshot journey;
  final LearningMilestoneProgress? next;

  @override
  Widget build(BuildContext context) {
    final LearningMilestoneProgress? focus = next;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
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
                Text(
                  '${journey.totalStudyHoursFloor}',
                  style: TextStyle(
                    color: AppDesignTokens.textPrimary,
                    fontSize: 42,
                    fontWeight: FontWeight.w900,
                    height: 1.05,
                  ),
                ),
                Text(
                  '累计学时 · ${journey.totalStudyDays} 天',
                  style: TextStyle(
                    color: AppDesignTokens.textSecondary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  '视听 ${journey.totalListenHoursFloor}h · 掌握 ${journey.masteredWords} 词',
                  style: TextStyle(
                    color: AppDesignTokens.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(
            width: 96,
            height: 96,
            child: Stack(
              alignment: Alignment.center,
              children: <Widget>[
                SizedBox(
                  width: 88,
                  height: 88,
                  child: CircularProgressIndicator(
                    value: focus?.ratio ?? 0,
                    strokeWidth: 8,
                    backgroundColor: AppDesignTokens.borderGray,
                    color: AppDesignTokens.brandGreen,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Text(
                    focus == null
                        ? '全部点亮'
                        : '还差\n${_remainingLabel(focus)}',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: AppDesignTokens.textPrimary,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      height: 1.25,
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

  String _remainingLabel(LearningMilestoneProgress m) {
    switch (m.def.unit) {
      case LearningMilestoneUnit.days:
        return '${m.remaining} 天';
      case LearningMilestoneUnit.hours:
        return '${m.remaining} 小时';
      case LearningMilestoneUnit.words:
        return '${m.remaining} 词';
      case LearningMilestoneUnit.bookComplete:
        if (m.bookLearned != null && m.bookTotal != null) {
          return '${m.bookTotal! - m.bookLearned!} 词';
        }
        return '读完';
    }
  }
}

class _BookCard extends StatelessWidget {
  const _BookCard({required this.book});

  final LearningBookProgress book;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: book.complete
              ? AppDesignTokens.brandGreen.withValues(alpha: 0.55)
              : AppDesignTokens.borderGray,
        ),
      ),
      child: Row(
        children: <Widget>[
          Container(
            width: 44,
            height: 56,
            decoration: BoxDecoration(
              color: AppDesignTokens.softWhite,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AppDesignTokens.borderGray),
            ),
            child: Icon(
              Icons.menu_book_rounded,
              color: AppDesignTokens.brandGreen,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  book.isTenThousandScale ? '万词书进度' : '当前词书',
                  style: TextStyle(
                    color: AppDesignTokens.textSecondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  book.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppDesignTokens.textPrimary,
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: book.ratio,
                    minHeight: 6,
                    backgroundColor: AppDesignTokens.borderGray,
                    color: AppDesignTokens.brandGreen,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  book.complete
                      ? '已读完 · ${book.total} 词'
                      : '已学 ${book.learned} / ${book.total}',
                  style: TextStyle(
                    color: AppDesignTokens.textSecondary,
                    fontSize: 12,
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

class _TrackSection extends StatelessWidget {
  const _TrackSection({required this.track, required this.items});

  final LearningMilestoneTrack track;
  final List<LearningMilestoneProgress> items;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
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
              Icon(_trackIcon(track), size: 18, color: AppDesignTokens.brandGreen),
              const SizedBox(width: 8),
              Text(
                track.labelCn,
                style: TextStyle(
                  color: AppDesignTokens.textPrimary,
                  fontWeight: FontWeight.w900,
                  fontSize: 15,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                track.subtitleCn,
                style: TextStyle(
                  color: AppDesignTokens.textSecondary,
                  fontSize: 12,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (int i = 0; i < items.length; i++)
            _MilestoneNode(
              item: items[i],
              isLast: i == items.length - 1,
            ),
        ],
      ),
    );
  }

  IconData _trackIcon(LearningMilestoneTrack track) => switch (track) {
        LearningMilestoneTrack.days => Icons.local_fire_department_outlined,
        LearningMilestoneTrack.studyHours => Icons.schedule_rounded,
        LearningMilestoneTrack.listenHours => Icons.headphones_outlined,
        LearningMilestoneTrack.vocab => Icons.auto_stories_outlined,
      };
}

class _MilestoneNode extends StatelessWidget {
  const _MilestoneNode({required this.item, required this.isLast});

  final LearningMilestoneProgress item;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final bool lit = item.unlocked;
    final bool focus = !lit && item.ratio > 0;
    final Color nodeColor = lit
        ? AppDesignTokens.brandGreen
        : focus
            ? AppDesignTokens.brandGreen.withValues(alpha: 0.85)
            : AppDesignTokens.textSecondary.withValues(alpha: 0.45);

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 28,
            child: Column(
              children: <Widget>[
                Container(
                  width: 18,
                  height: 18,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: lit ? AppDesignTokens.brandGreen : Colors.transparent,
                    border: Border.all(color: nodeColor, width: 2.5),
                  ),
                  child: lit
                      ? const Icon(Icons.check, size: 11, color: Colors.white)
                      : null,
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 2,
                      margin: const EdgeInsets.symmetric(vertical: 2),
                      color: AppDesignTokens.borderGray,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: isLast ? 6 : 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    item.def.title,
                    style: TextStyle(
                      color: lit || focus
                          ? AppDesignTokens.textPrimary
                          : AppDesignTokens.textSecondary,
                      fontWeight: FontWeight.w800,
                      fontSize: 14,
                    ),
                  ),
                  Text(
                    item.def.description,
                    style: TextStyle(
                      color: AppDesignTokens.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                  if (focus) ...<Widget>[
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: LinearProgressIndicator(
                        value: item.ratio,
                        minHeight: 5,
                        backgroundColor: AppDesignTokens.borderGray,
                        color: AppDesignTokens.brandGreen,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _progressCaption(item),
                      style: TextStyle(
                        color: AppDesignTokens.brandGreen,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _progressCaption(LearningMilestoneProgress m) {
    switch (m.def.unit) {
      case LearningMilestoneUnit.days:
        return '${m.current} / ${m.target} 天';
      case LearningMilestoneUnit.hours:
        return '${m.current} / ${m.target} 小时';
      case LearningMilestoneUnit.words:
        return '${m.current} / ${m.target} 词';
      case LearningMilestoneUnit.bookComplete:
        if (m.bookLearned != null && m.bookTotal != null) {
          return '${m.bookLearned} / ${m.bookTotal}';
        }
        return '未完成';
    }
  }
}
