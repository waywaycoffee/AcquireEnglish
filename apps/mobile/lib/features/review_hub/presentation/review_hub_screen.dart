import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../navigation/presentation/navigation_destination.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';
import '../../words/presentation/word_review_settings_sheet.dart';
import 'review_recall_theme.dart';
import 'widgets/review_today_section.dart';

/// Pencil 复习中心：今日计划 / 收藏统计 / 再见一面 / 坚持痕迹。
class ReviewHubScreen extends ConsumerWidget {
  const ReviewHubScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return PadScaffold(
      currentDestination: AppNavDestination.homeConfig,
      showContinueLearning: false,
      backgroundColor: ReviewRecallTheme.bg,
      topBar: PadTopBar(
        title: '复习',
        description: '先回忆，再核对，如实评分',
        actions: <Widget>[
          IconButton(
            tooltip: '分享打卡',
            onPressed: () => context.push(
              '/share/moments?kind=review&title=${Uri.encodeComponent('今日复习')}',
            ),
            icon: const Icon(
              Icons.ios_share_rounded,
              color: ReviewRecallTheme.textSecondary,
            ),
          ),
          IconButton(
            tooltip: '让计划适合你',
            onPressed: () => showWordReviewSettingsSheet(context),
            icon: const Icon(
              Icons.tune_rounded,
              color: ReviewRecallTheme.textSecondary,
            ),
          ),
        ],
      ),
      body: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 110),
        children: const <Widget>[
          ReviewTodaySection(),
        ],
      ),
    );
  }
}
