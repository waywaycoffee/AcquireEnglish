import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../constants/strings.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import 'level_probe_screen.dart';

/// Overflow entry for secondary tutor capabilities (keeps home uncluttered).
Future<void> showTutorMoreSheet(
  BuildContext context, {
  VoidCallback? onMasteryPath,
  VoidCallback? onOralPractice,
  bool masteryBusy = false,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: AppDesignTokens.appWhite,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
    ),
    builder: (BuildContext ctx) {
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ListTile(
              leading: Icon(Icons.timeline_rounded, color: AppDesignTokens.navAccent),
              title: const Text('掌握路径'),
              subtitle: const Text('按六维内分与词书生成阶段计划'),
              onTap: masteryBusy
                  ? null
                  : () {
                      Navigator.of(ctx).pop();
                      onMasteryPath?.call();
                    },
            ),
            ListTile(
              leading: Icon(Icons.mic_rounded, color: AppDesignTokens.navAccent),
              title: const Text('口语一句'),
              subtitle: const Text('生成跟读句 · 走 SOE 评测'),
              onTap: () {
                Navigator.of(ctx).pop();
                onOralPractice?.call();
              },
            ),
            ListTile(
              leading: Icon(Icons.route_rounded, color: AppDesignTokens.navAccent),
              title: const Text('课程模式'),
              onTap: () {
                Navigator.of(ctx).pop();
                context.push('/ai-tutor/curriculum');
              },
            ),
            ListTile(
              leading: Icon(Icons.radar_outlined, color: AppDesignTokens.navAccent),
              title: const Text('六维水平探针（内测）'),
              onTap: () {
                Navigator.of(ctx).pop();
                context.push(LevelProbeScreen.route);
              },
            ),
            ListTile(
              leading: Icon(Icons.photo_camera_outlined, color: AppDesignTokens.navAccent),
              title: const Text(Strings.photoChat),
              onTap: () {
                Navigator.of(ctx).pop();
                context.push('/ai-tutor/photo');
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      );
    },
  );
}