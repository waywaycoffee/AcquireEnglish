import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../router/app_router.dart';
import '../../membership/presentation/pro_member_badge.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../sync/data/user_assets_service.dart';
import '../../sync/presentation/user_assets_provider.dart';
import '../domain/syllabus_book.dart';

/// Shared「开始背」entry for 《情景记忆》 (home 今日复习 + Growth hub).
Future<void> startSceneMemoryMemorize(
  BuildContext context,
  WidgetRef ref,
) async {
  final UserAssetsSnapshot? assets = ref.read(userAssetsProvider).asData?.value;
  if (!isProMembership(assets?.activeMembership)) {
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        backgroundColor: AppDesignTokens.appWhite,
        title: Text(
          '《情景记忆》开始背',
          style: TextStyle(color: AppDesignTokens.textPrimary),
        ),
        content: Text(
          '浏览收藏与回看原句免费。把《情景记忆》放进遗忘曲线复习是高级功能，开通后可开始背。',
          style: TextStyle(color: AppDesignTokens.textSecondary),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('继续浏览'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppDesignTokens.brandGreen,
              foregroundColor: AppDesignTokens.onAccent,
            ),
            onPressed: () {
              Navigator.pop(ctx);
              context.push(SGRoute.membership.route);
            },
            child: const Text('了解会员'),
          ),
        ],
      ),
    );
    return;
  }
  if (!context.mounted) return;
  await context.push(
    '${SGRoute.reviewSession.route}'
    '?deck=syllabus&book=${Uri.encodeComponent(kSceneMemoryBookId)}&learn=1',
  );
}
