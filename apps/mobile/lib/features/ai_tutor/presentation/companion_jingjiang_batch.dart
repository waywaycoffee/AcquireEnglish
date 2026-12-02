import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../authentication/presentation/account_storage.dart';
import '../../daily_path/data/today_journey_store.dart';
import '../../digital_human/domain/coach_explain_style.dart';
import '../../digital_human/presentation/coach_explain_style_provider.dart';
import '../../digital_human/presentation/guided_lesson_layer.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../data/companion_teach_queue_store.dart';
import '../domain/companion_mode.dart';
import '../domain/companion_teach_policy.dart';
import 'ai_tutor_session_screen.dart';
import 'companion_ball_controller.dart';

/// Prompt after today's video + reading are done: walk through queued points.
Future<bool?> showJingjiangBatchPromptSheet(
  BuildContext context, {
  required int pointCount,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    backgroundColor: AppDesignTokens.appWhite,
    showDragHandle: true,
    builder: (BuildContext ctx) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                '今日精讲',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: AppDesignTokens.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '学完今日视频与阅读后，记下了 $pointCount 个知识点。'
                '要不要现在陪你讲一遍？',
                style: TextStyle(
                  color: AppDesignTokens.textSecondary,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('开始精讲'),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(
                  '稍后再说',
                  style: TextStyle(color: AppDesignTokens.textSecondary),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// Open one-sitting batch teach (same content style as 伴学 / daily_lesson).
///
/// Prefer guided lesson layer with `today_journey` context; falls back to
/// `/ai-tutor/session` when [preferSession] is true.
Future<void> openJingjiangBatchSession(
  BuildContext context,
  WidgetRef ref, {
  bool preferSession = false,
  bool preferPush = true,
}) async {
  final String account = ref.read(studyAccountProvider);
  final DateTime today = DateTime.now();
  final CompanionTeachQueueStore queue =
      CompanionTeachQueueStore(account, today);
  if (queue.isEmpty) return;

  final String passage = queue.buildBatchPassage();
  final String excerpt = queue.buildBatchExcerpt();
  final TodayJourneyStore journey = TodayJourneyStore(account, today);

  if (preferSession) {
    final Uri uri = Uri(
      path: AiTutorSessionScreen.route,
      queryParameters: <String, String>{
        'mode': CompanionMode.dailyLesson.sessionQueryMode,
        'companion': CompanionMode.dailyLesson.apiValue,
        'material': 'today_journey',
        'type': 'today_journey',
        if (excerpt.isNotEmpty) 'excerpt': excerpt,
        if (passage.isNotEmpty) 'passage': passage,
        'auto': 'explain',
      },
    );
    if (preferPush) {
      await context.push(uri.toString());
    } else {
      context.go(uri.toString());
    }
    // Session pop counts as completing today's精讲 sitting.
    await queue.markBatchCompletedAndClear();
    ref.read(companionBallProvider.notifier).syncPendingFromStore();
    if (!journey.oralTrackDone) {
      await journey.markOralTrackDone();
    }
    return;
  }

  final CoachExplainStyle style = ref.read(coachExplainStyleProvider);
  final String extra = style.speaksChinese
      ? '精讲模式·今日批量要点。请按下面记下的知识点依次讲解→跟读→轻提问→小结，'
          '不要用与素材无关的通用套话。\n$passage'
      : 'Guided review of today\'s saved points. Walk through each item with '
          'explain → shadow → light quiz → wrap-up. Stay grounded; no generic filler. '
          'English-only teacher narration.\n$passage';
  await showGuidedLessonLayer(
    context,
    materialType: 'today_journey',
    materialId: 'today_journey',
    extraContext: extra,
  );

  // Guided finish already calls markOralTrackDone; clear queue only then.
  final TodayJourneyStore refreshed = TodayJourneyStore(account, today);
  if (refreshed.oralTrackDone) {
    await queue.markBatchCompletedAndClear();
    ref.read(companionBallProvider.notifier).syncPendingFromStore();
  }
}

/// Home / ball entry: show prompt when gate matches, then start or dismiss.
Future<void> offerJingjiangBatchIfReady(
  BuildContext context,
  WidgetRef ref, {
  bool forcePrompt = false,
}) async {
  final CompanionTeachPolicy policy = ref.read(companionBallProvider).mode;
  if (!policy.isJingjiang) return;

  final String account = ref.read(studyAccountProvider);
  final DateTime today = DateTime.now();
  final TodayJourneyStore journey = TodayJourneyStore(account, today);
  final CompanionTeachQueueStore queue =
      CompanionTeachQueueStore(account, today);
  final TodayStudyPlan plan = journey.studyPlan;

  if (!forcePrompt && !queue.shouldPromptBatch(plan)) return;
  if (!queue.canOfferBatch(plan)) return;

  final bool? start = await showJingjiangBatchPromptSheet(
    context,
    pointCount: queue.length,
  );
  if (!context.mounted) return;
  if (start == true) {
    await openJingjiangBatchSession(context, ref);
  } else if (start == false) {
    await queue.dismissPrompt();
  }
}

/// Compact home-card CTA when 精讲 queue is ready after video+reading.
class JingjiangBatchHomeBanner extends ConsumerWidget {
  const JingjiangBatchHomeBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final CompanionTeachPolicy policy =
        ref.watch(companionBallProvider.select((s) => s.mode));
    if (!policy.isJingjiang) return const SizedBox.shrink();

    final String account = ref.watch(studyAccountProvider);
    final CompanionTeachQueueStore queue =
        CompanionTeachQueueStore.forAccount(account);
    final TodayStudyPlan plan =
        TodayJourneyStore(account, DateTime.now()).studyPlan;
    if (!queue.shouldPromptBatch(plan)) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Material(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => unawaited(offerJingjiangBatchIfReady(context, ref)),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Row(
              children: <Widget>[
                Icon(
                  Icons.auto_stories_rounded,
                  color: AppDesignTokens.primaryBlue,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '今日精讲就绪',
                        style: TextStyle(
                          color: AppDesignTokens.textPrimary,
                          fontWeight: FontWeight.w800,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '视频与阅读已完成 · ${queue.length} 个知识点可讲一遍',
                        style: TextStyle(
                          color: AppDesignTokens.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: () =>
                      unawaited(offerJingjiangBatchIfReady(context, ref)),
                  child: const Text('去精讲'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
