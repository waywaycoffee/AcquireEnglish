import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../digital_human/data/digital_human_catalog.dart';
import '../../navigation/presentation/navigation_destination.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../shared/presentation/shell_top_chrome.dart';
import '../domain/tutor_focus_material.dart';
import 'ai_tutor_liveclass_screen.dart';

/// 私教 · AI 口语课堂首页（与「伴读」素材状态机分离）。
class PrivateTutorHomeScreen extends ConsumerWidget {
  const PrivateTutorHomeScreen({super.key});

  static const String route = '/private-tutor';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final DigitalHumanPersona persona =
        ref.watch(learningSettingsProvider).selectedDigitalHuman;
    final String personaName =
        tutorPersonaDisplayName(persona.id, persona.displayName);

    return PadScaffold(
      currentDestination: AppNavDestination.privateTutor,
      showContinueLearning: false,
      backgroundColor: AppDesignTokens.softWhite,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          children: <Widget>[
            const ShellTopChrome(
              searchHint: '搜索视频',
              filesLabeled: true,
            ),
            Text(
              '私教 · 口语课',
              style: TextStyle(
                color: AppDesignTokens.textPrimary,
                fontSize: 26,
                fontWeight: FontWeight.w800,
                height: 1.2,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'AI 生成的真实口语课堂 · 左大屏板书 · 右数字人与出镜',
              style: TextStyle(
                color: AppDesignTokens.textSecondary,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 16),
            Container(
              decoration: BoxDecoration(
                color: AppDesignTokens.appWhite,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppDesignTokens.borderGray),
                boxShadow: AppDesignTokens.toyCardShadow,
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  SizedBox(
                    height: 168,
                    child: Stack(
                      fit: StackFit.expand,
                      children: <Widget>[
                        ColoredBox(color: AppDesignTokens.softGray),
                        Image.asset(
                          persona.assetPath,
                          fit: BoxFit.cover,
                          alignment: const Alignment(0, -0.2),
                          errorBuilder: (
                            BuildContext context,
                            Object error,
                            StackTrace? st,
                          ) {
                            return ColoredBox(
                              color: AppDesignTokens.navAccentSoft,
                              child: Icon(
                                Icons.school_rounded,
                                size: 64,
                                color: AppDesignTokens.navAccent,
                              ),
                            );
                          },
                        ),
                        Positioned(
                          left: 12,
                          top: 12,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: AppDesignTokens.navAccent,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              '私教老师 · $personaName',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          '今日口语课',
                          style: TextStyle(
                            color: AppDesignTokens.textPrimary,
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '与「伴读」不同：这里不是围着当前视频/小说闲聊出题，'
                          '而是一节完整的 AI 口语课（讲解 → 跟读 → 练习 → 小结）。'
                          '板书截图不跳回原片。',
                          style: TextStyle(
                            color: AppDesignTokens.textSecondary,
                            fontSize: 13,
                            height: 1.45,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 14),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            onPressed: () => unawaited(
                              context.push(
                                AiTutorLiveclassScreen.route,
                                extra: const TutorLiveclassArgs(),
                              ),
                            ),
                            style: FilledButton.styleFrom(
                              backgroundColor: AppDesignTokens.navAccent,
                              foregroundColor: AppDesignTokens.onAccent,
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            child: const Text(
                              '试听一节私教课（样例）',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 15,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '样例不扣额度 · 横屏上课体验最佳',
                          style: TextStyle(
                            color: AppDesignTokens.textSecondary,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppDesignTokens.appWhite,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppDesignTokens.borderGray),
              ),
              child: Text(
                '之后「每天一节私教课」会走 AI 生成 + 商业额度；'
                '伴读仍只服务你正在看的视频 / 正在读的小说。',
                style: TextStyle(
                  color: AppDesignTokens.textSecondary,
                  fontSize: 12,
                  height: 1.45,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
