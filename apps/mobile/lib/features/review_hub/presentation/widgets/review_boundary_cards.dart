import 'package:flutter/material.dart';

import '../review_recall_theme.dart';

/// Pencil R06 边界态卡片（空队列 / 今日已清 / 中断续学 / 保存失败）。
enum ReviewBoundaryKind { empty, noDue, interrupted, saveFailed }

class ReviewBoundaryCard extends StatelessWidget {
  const ReviewBoundaryCard({
    required this.kind,
    required this.onPrimary,
    this.onSecondary,
    this.graded = 0,
    this.remaining = 0,
    super.key,
  });

  final ReviewBoundaryKind kind;
  final VoidCallback onPrimary;
  final VoidCallback? onSecondary;
  final int graded;
  final int remaining;

  @override
  Widget build(BuildContext context) {
    final _Copy copy = switch (kind) {
      ReviewBoundaryKind.empty => const _Copy(
          title: '从喜欢的内容开始',
          body: '还没有可复习内容。在播放器收藏一个单词，或把表达加入短语库。',
          primary: '去发现一段好内容',
        ),
      ReviewBoundaryKind.noDue => const _Copy(
          title: '今天暂时没有到期内容',
          body: '下次到期由计划实时显示。可以自由练习，也可以继续学新内容。',
          primary: '自由练习已学内容',
        ),
      ReviewBoundaryKind.interrupted => _Copy(
          title: '稍后继续，进度不会丢',
          body: '已评分 $graded 条已保存，剩余 $remaining 条待完成。未评分卡片仍留在队列中。',
          primary: '继续复习',
          secondary: '保存并退出',
        ),
      ReviewBoundaryKind.saveFailed => const _Copy(
          title: '这条评分还没有保存',
          body: '保留当前答案和所选评分，重试成功后再进入下一条。不会显示虚假的完成状态。',
          primary: '重试保存',
          caption: '保存中禁用评分按钮；重试不得重复计次。',
          danger: true,
        ),
    };

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      decoration: BoxDecoration(
        color: copy.danger
            ? ReviewRecallTheme.cardDanger
            : ReviewRecallTheme.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: copy.danger
              ? ReviewRecallTheme.rateAgain.withValues(alpha: 0.55)
              : ReviewRecallTheme.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            copy.title,
            style: const TextStyle(
              color: ReviewRecallTheme.textPrimary,
              fontSize: 20,
              fontWeight: FontWeight.w900,
              height: 1.25,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            copy.body,
            style: const TextStyle(
              color: ReviewRecallTheme.textSecondary,
              fontSize: 14,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 16),
          if (copy.secondary != null && onSecondary != null)
            Row(
              children: <Widget>[
                TextButton(
                  onPressed: onPrimary,
                  child: Text(
                    copy.primary,
                    style: const TextStyle(
                      color: ReviewRecallTheme.lime,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: onSecondary,
                  child: Text(
                    copy.secondary!,
                    style: const TextStyle(
                      color: ReviewRecallTheme.lime,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            )
          else
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: onPrimary,
                style: ReviewRecallTheme.primaryButton,
                child: Text(copy.primary),
              ),
            ),
          if (copy.caption != null) ...<Widget>[
            const SizedBox(height: 10),
            Text(
              copy.caption!,
              style: const TextStyle(
                color: ReviewRecallTheme.textMuted,
                fontSize: 12,
                height: 1.4,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Copy {
  const _Copy({
    required this.title,
    required this.body,
    required this.primary,
    this.secondary,
    this.caption,
    this.danger = false,
  });

  final String title;
  final String body;
  final String primary;
  final String? secondary;
  final String? caption;
  final bool danger;
}
