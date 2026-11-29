import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../shared/presentation/pad/app_design_tokens.dart';
import '../data/reading_slice_store.dart';
import '../domain/reading_doc.dart';
import '../domain/reading_series_slice.dart';
import 'reading_book_cover.dart';
import 'reading_slice_end_practice_screen.dart';

/// Mock 15 · 今日片卡片: 今日 badge, 第 N/M 片, cover, progress ring, 继续读.
///
/// Renders nothing when the learner is not following a long book.
class ReadingDailySliceCard extends ConsumerWidget {
  const ReadingDailySliceCard({this.margin = EdgeInsets.zero, super.key});

  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ReadingActiveSlice? active = ref.watch(readingActiveSliceProvider);
    if (active == null) return const SizedBox.shrink();
    return Padding(
      padding: margin,
      child: ReadingDailySliceCardBody(
        active: active,
        onPrimary: () => unawaited(_primary(context, ref, active)),
      ),
    );
  }

  Future<void> _primary(
    BuildContext context,
    WidgetRef ref,
    ReadingActiveSlice active,
  ) async {
    final String id = Uri.encodeComponent(active.doc.id);
    if (active.finished) {
      unawaited(context.push('/reading/$id?full=1'));
      return;
    }
    if (active.doneToday) {
      final bool ok = await ref
          .read(readingSliceProvider.notifier)
          .grantFreeExtra(active.doc.id);
      if (!context.mounted) return;
      if (!ok) {
        await showReadingSliceExtraVipSheet(context);
        return;
      }
    }
    unawaited(
      context.push('/reading/$id?slice=${active.progress.currentIndex}'),
    );
  }
}

/// Pure presentation of the card (testable without providers).
class ReadingDailySliceCardBody extends StatelessWidget {
  const ReadingDailySliceCardBody({
    required this.active,
    required this.onPrimary,
    super.key,
  });

  final ReadingActiveSlice active;
  final VoidCallback onPrimary;

  @override
  Widget build(BuildContext context) {
    final ReadingDoc doc = active.doc;
    final ReadingSeriesSlice slice = active.slice;
    final bool done = active.doneToday;
    final bool finished = active.finished;
    final String title = doc.titleZh.trim().isNotEmpty
        ? doc.titleZh.trim()
        : doc.title;
    final String subtitle = doc.titleZh.trim().isNotEmpty ? doc.title : '';
    final String badge = finished
        ? '已读完'
        : done
            ? '今日已完成'
            : '今日';
    final String meta = finished
        ? '全书 ${slice.sliceTotal} 片'
        : '第 ${slice.fraction} 片 · 约 ${slice.estimatedMinutes} 分钟 · ${slice.wordCount} 词';
    final String cta = finished
        ? '浏览全书'
        : done
            ? '再读一片'
            : '继续读';
    final String? recap = active.previous == null
        ? null
        : '上一片 · ${active.previous!.label}';
    final String hint = finished
        ? '整本读完了，随时回看'
        : done
            ? '明天继续第 ${slice.number} 片'
            : active.lapsed
                ? '就 ${slice.estimatedMinutes} 分钟 · 接着读第 ${slice.number} 片'
                : '继续你的学习';
    final double pct = active.progress.fractionDone;

    return DecoratedBox(
      key: const Key('reading-daily-slice-card'),
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppDesignTokens.borderGray),
        boxShadow: AppDesignTokens.toyCardShadow,
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: BoxDecoration(
                color: done || finished
                    ? AppDesignTokens.navAccentSoft
                    : AppDesignTokens.navAccent,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                badge,
                style: TextStyle(
                  color: done || finished
                      ? AppDesignTokens.navAccent
                      : AppDesignTokens.onAccent,
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppDesignTokens.textPrimary,
                fontSize: 26,
                height: 1.15,
                fontWeight: FontWeight.w900,
              ),
            ),
            if (subtitle.isNotEmpty) ...<Widget>[
              const SizedBox(height: 4),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: AppDesignTokens.textSecondary,
                  fontSize: 14,
                ),
              ),
            ],
            const SizedBox(height: 10),
            Text(
              meta,
              style: TextStyle(
                color: AppDesignTokens.textSecondary,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (recap != null) ...<Widget>[
              const SizedBox(height: 2),
              Text(
                recap,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: AppDesignTokens.textSecondary.withValues(alpha: 0.8),
                  fontSize: 12,
                ),
              ),
            ],
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: SizedBox(
                    width: 96,
                    height: 140,
                    child: ReadingBookCover(
                      title: doc.displayTitle,
                      level: doc.level,
                      coverUrl: doc.coverUrl,
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    children: <Widget>[
                      SizedBox(
                        width: 104,
                        height: 104,
                        child: Stack(
                          alignment: Alignment.center,
                          children: <Widget>[
                            SizedBox.expand(
                              child: CircularProgressIndicator(
                                value: pct,
                                strokeWidth: 7,
                                strokeCap: StrokeCap.round,
                                color: AppDesignTokens.navAccent,
                                backgroundColor: AppDesignTokens.borderGray,
                              ),
                            ),
                            Column(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Text(
                                  '${(pct * 100).round()}%',
                                  key: const Key('reading-daily-slice-pct'),
                                  style: TextStyle(
                                    color: AppDesignTokens.textPrimary,
                                    fontSize: 22,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                                Text(
                                  '全书进度',
                                  style: TextStyle(
                                    color: AppDesignTokens.textSecondary,
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          key: const Key('reading-daily-slice-cta'),
                          style: FilledButton.styleFrom(
                            backgroundColor: AppDesignTokens.navAccent,
                            foregroundColor: AppDesignTokens.onAccent,
                            minimumSize: const Size.fromHeight(46),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: onPrimary,
                          child: Text(
                            cta,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        hint,
                        maxLines: 2,
                        textAlign: TextAlign.center,
                        overflow: TextOverflow.ellipsis,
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
          ],
        ),
      ),
    );
  }
}
