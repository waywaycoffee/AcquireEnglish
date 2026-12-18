import 'dart:async';
import '../../learner_model/presentation/learner_skill_profile_provider.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../authentication/presentation/auth_session.dart';
import '../../digital_human/data/digital_human_catalog.dart';
import '../../digital_human/domain/coach_explain_style.dart';
import '../../digital_human/presentation/coach_explain_style_provider.dart';
import '../../learn_loop/data/learn_loop_client.dart';
import '../../navigation/presentation/navigation_destination.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../shared/presentation/shell_top_chrome.dart';
import '../domain/liveclass_sample_lesson.dart';
import '../domain/private_tutor_daily_theme.dart';
import '../domain/tutor_focus_material.dart';
import 'ai_tutor_liveclass_screen.dart';
import 'fsrs_tutor_lesson.dart';
import 'tutor_duration.dart';

/// 私教 · AI 口语课堂首页（与「伴读」素材状态机分离）。
class PrivateTutorHomeScreen extends ConsumerStatefulWidget {
  const PrivateTutorHomeScreen({super.key});

  static const String route = '/private-tutor';

  @override
  ConsumerState<PrivateTutorHomeScreen> createState() =>
      _PrivateTutorHomeScreenState();
}

class _PrivateTutorHomeScreenState extends ConsumerState<PrivateTutorHomeScreen> {
  bool _busy = false;

  LearnLoopClient _loop() => LearnLoopClient(
        apiBaseUrl: ref.read(learningSettingsProvider).resolvedCloudApiBaseUrl,
        authToken: ref.read(authSessionProvider).accessToken,
      );

  /// Generate a real oral lesson via ECS. Never silently open the borrow sample.
  Future<void> _openGeneratedClass() async {
    if (_busy) return;
    final String token = ref.read(authSessionProvider).accessToken.trim();
    if (token.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先登录后再开始私教课')),
      );
      return;
    }

    final PrivateTutorDailyTheme theme = personalLesson(ref.read(learnerSkillProfileProvider.notifier).probes(), DateTime.now());
    final String day = PrivateTutorDailyTheme.dayKey();
    final int minutes = ref.read(tutorMinutesProvider);
    // ECS caches courseware by material ID, not by the extra prompt.
    final String materialId = 'daily_oral_${day}_${theme.slug}_${minutes}m';
    final CoachExplainStyle style = ref.read(coachExplainStyleProvider);
    final String extra = style.speaksChinese
        ? '生成一节完整的英语口语私教课（讲解→跟读→练习→小结）。 '
            '课时上限 $minutes 分钟。预留孩子作答时间，最后半分钟只做小结，不再追问。'
            '今日主题：${theme.labelZh}（${theme.promptHint}）。 '
            '目标词：${theme.words.join(' / ')}。 '
            '旁白与例句必须围绕该主题重新组织，禁止使用影视样例台词 '
            '「Can I borrow this?」或借还书场景作为唯一内容。 '
            '场景要口语化，适合数字人课堂板书。'
        : 'Build a full spoken English private-tutor lesson '
            '(explain → shadow → practice → wrap-up). '
            'Keep the whole class within $minutes minutes, including learner responses. '
            'Use the last 30 seconds for a short recap, with no new questions. '
            'Today theme: ${theme.labelZh} (${theme.promptHint}). '
            'Target words: ${theme.words.join(' / ')}. '
            'Narration and examples must be freshly organized around this theme; '
            'do not reuse film sample lines like "Can I borrow this?" as the only content. '
            'Keep scenes oral and board-friendly. English-only teacher speech.';

    setState(() => _busy = true);
    try {
      Future<Map<String, dynamic>> generate({bool force = false}) =>
          _loop().createBasicLesson(
            materialType: 'private_tutor',
            materialId: materialId,
            words: theme.words,
            extraContext: extra,
            forceRegenerate: force,
            withTts: true,
            explainStyle: style.storageValue,
          );

      Map<String, dynamic> lesson = await generate();
      if (!mounted) return;

      // Stale cache of a previous server-side template → force a real generate.
      if (lesson['source'] == 'fallback' && lesson['cached'] == true) {
        lesson = await generate(force: true);
        if (!mounted) return;
      }

      final String source = '${lesson['source'] ?? ''}'.trim();
      if (source == 'fallback') {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('私教课件生成失败，请稍后重试')),
        );
        return;
      }

      final LiveclassLesson? live =
          LiveclassLesson.tryFromGeneratedPayload(lesson);
      if (live == null || live.id == sampleFilmBorrowLesson.id) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('私教课件生成失败，请稍后重试')),
        );
        return;
      }

      await context.push(
        AiTutorLiveclassScreen.route,
        extra: TutorLiveclassArgs(lesson: live, minutes: minutes),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('评测服务暂未开通或网络异常，请稍后重试'),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reviewWithTutor() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await openFsrsTutorLesson(context);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final DigitalHumanPersona persona =
        ref.watch(learningSettingsProvider).selectedDigitalHuman;
    final String personaName =
        tutorPersonaDisplayName(persona.id, persona.displayName);
    final PrivateTutorDailyTheme theme = personalLesson(ref.watch(learnerSkillProfileProvider.notifier).probes(), DateTime.now());

    final bool ready = ref.watch(
      fsrsTutorCountProvider.select((int n) => n >= minFsrsTutorItems),
    );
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
              'AI 生成口语课 · 外教回放舞台 · 课件 / 词汇 / 笔记',
              style: TextStyle(
                color: AppDesignTokens.textSecondary,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerLeft,
              child: IgnorePointer(
                ignoring: _busy,
                child: const TutorDurationPicker(),
              ),
            ),
            const SizedBox(height: 12),
            Material(
              color: AppDesignTokens.navAccentSoft,
              borderRadius: BorderRadius.circular(18),
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                leading: Icon(Icons.history_edu_rounded, color: AppDesignTokens.navAccent),
                title: const Text('每日精品私教课', style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(ready
                    ? '和 $personaName 一起练习 · ${ref.watch(tutorMinutesProvider)} 分钟'
                    : '近期可复习的知识点还不够，积累到 $minFsrsTutorItems 项就能开课。'),
                trailing: ready ? const Icon(Icons.chevron_right_rounded) : null,
                onTap: ready && !_busy ? _reviewWithTutor : null,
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
                          '今日口语课 · ${theme.labelZh}',
                          style: TextStyle(
                            color: AppDesignTokens.textPrimary,
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '与「伴读」不同：这里不是围着当前视频 / 小说 / 绘本闲聊出题，'
                          '而是一节完整的 AI 口语课（讲解 → 跟读 → 练习 → 小结）。'
                          '今日焦点：${theme.words.join(' · ')}。',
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
                            onPressed: _busy
                                ? null
                                : () => unawaited(_openGeneratedClass()),
                            style: FilledButton.styleFrom(
                              backgroundColor: AppDesignTokens.navAccent,
                              foregroundColor: AppDesignTokens.onAccent,
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            child: Text(
                              _busy ? '正在生成今日私教课…' : '开始今日私教课',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 15,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '课件会按所选课时准备，进入课堂后开始计时。',
                          style: TextStyle(
                            color: AppDesignTokens.textSecondary,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: <Widget>[
                            TextButton(
                              onPressed: _busy
                                  ? null
                                  : () => unawaited(
                                        context.push(
                                          AiTutorLiveclassScreen.route,
                                          extra: const TutorLiveclassArgs(),
                                        ),
                                      ),
                              child: Text(
                                '影视样例',
                                style: TextStyle(
                                  color: AppDesignTokens.navAccent,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: _busy
                                  ? null
                                  : () => unawaited(
                                        context.push(
                                          AiTutorLiveclassScreen.route,
                                          extra: const TutorLiveclassArgs(
                                            preferNovelSample: true,
                                          ),
                                        ),
                                      ),
                              child: Text(
                                '小说样例',
                                style: TextStyle(
                                  color: AppDesignTokens.brandTeal,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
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
                '复习课和今日私教课都会按所选课时收尾，随时可以提前结束。'
                '影视和小说样例仅供预览。',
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
