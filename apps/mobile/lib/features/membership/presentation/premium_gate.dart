import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../router/app_router.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';

/// Why the free account was stopped. Copy follows the linked-acquisition PRD.
enum PremiumGateKind {
  video,
  reading,
  readingAudio,
  videoFeature,
  sceneMemory,
  exam,
  generic,
}

String premiumGateMessage(PremiumGateKind kind) {
  switch (kind) {
    case PremiumGateKind.video:
      return '这支视频需要高级会员。免费版只能看免费资源。';
    case PremiumGateKind.reading:
    case PremiumGateKind.readingAudio:
      return '阅读声音和更多文章需要高级会员。免费版只能看免费文章，没有声音。';
    case PremiumGateKind.videoFeature:
      return '这是视频高级功能。磨耳朵、听写、尚雯婕学习法和 LS100 需要高级会员。'
          '免费视频仍可以查词、上下句、变速、单句循环、收藏和单句跟读。';
    case PremiumGateKind.sceneMemory:
      return '《情景记忆》的遗忘曲线复习需要高级会员。收藏和回看原句仍然免费，考纲词书不限张数。';
    case PremiumGateKind.exam:
      return '更多考试题需要高级会员。各考试的入门题、专项练习和错题本仍然免费。';
    case PremiumGateKind.generic:
      return '这项能力需要高级会员。免费版可以看免费视频和免费文章，考纲词书不限张数。';
  }
}

PremiumGateKind premiumGateKindForModule(String moduleCode) {
  switch (moduleCode.trim()) {
    case 'video':
    case 'acquire_listening':
      return PremiumGateKind.video;
    case 'reading':
    case 'acquire_reading':
      return PremiumGateKind.reading;
    case 'exam':
    case 'exam_reading':
    case 'exam_listening':
      return PremiumGateKind.exam;
    default:
      return PremiumGateKind.generic;
  }
}

Future<void> showAdvancedMembershipGate(
  BuildContext context, {
  required PremiumGateKind kind,
}) async {
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    backgroundColor: AppDesignTokens.appWhite,
    builder: (BuildContext sheetContext) {
      final TextStyle? titleStyle = Theme.of(sheetContext)
          .textTheme
          .titleLarge
          ?.copyWith(color: AppDesignTokens.textPrimary);
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text('高级会员', style: titleStyle),
              const SizedBox(height: 8),
              Text(
                premiumGateMessage(kind),
                style: TextStyle(
                  color: AppDesignTokens.textSecondary,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppDesignTokens.brandGreen,
                  foregroundColor: AppDesignTokens.onAccent,
                ),
                onPressed: () {
                  Navigator.pop(sheetContext);
                  context.push(SGRoute.membership.route);
                },
                child: const Text('了解高级会员'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(sheetContext),
                child: const Text('稍后再说'),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// Member-only player practice. Single-sentence shadow stays outside this sheet.
Future<String?> showShangWenjieMethodSheet(BuildContext context) {
  return showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    backgroundColor: AppDesignTokens.appWhite,
    builder: (BuildContext sheetContext) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                '尚雯婕学习法',
                style: Theme.of(sheetContext).textTheme.titleLarge?.copyWith(
                      color: AppDesignTokens.textPrimary,
                    ),
              ),
              const SizedBox(height: 8),
              Text(
                '同一集按盲听、听写、读懂、再跟读到原速走完。单句跟读仍然可以在免费视频里做。',
                style: TextStyle(
                  color: AppDesignTokens.textSecondary,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppDesignTokens.brandGreen,
                  foregroundColor: AppDesignTokens.onAccent,
                ),
                onPressed: () => Navigator.pop(sheetContext, 'blind'),
                child: const Text('从盲听开始'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(sheetContext, 'dictation'),
                child: const Text('进入听写'),
              ),
            ],
          ),
        ),
      );
    },
  );
}
