import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../authentication/presentation/auth_session.dart';
import '../../digital_human/data/digital_human_catalog.dart';
import '../../digital_human/data/guided_lesson_client.dart';
import '../../digital_human/domain/coach_explain_style.dart';
import '../../digital_human/presentation/coach_explain_style_provider.dart';
import '../../digital_human/presentation/guided_lesson_layer.dart';
import '../../learn_loop/data/learn_loop_client.dart';
import '../../navigation/presentation/navigation_destination.dart';
import '../../navigation/presentation/sidebar_collapsed_provider.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../shared/presentation/shell_top_chrome.dart';
import '../../shared/presentation/tab_switch_placeholder.dart';
import '../domain/tutor_focus_material.dart';

/// Fused AI 导师 · 数字人 home (Pencil confirm-ai-tutor-home).
///
/// Avatar stage + 精讲/答疑 share one focus material. Learning goals live only
/// on Home › 配置 — never on this surface.
class AiTutorScreen extends ConsumerStatefulWidget {
  const AiTutorScreen({
    this.materialId = '',
    this.materialType = '',
    super.key,
  });

  final String materialId;
  final String materialType;

  @override
  ConsumerState<AiTutorScreen> createState() => _AiTutorScreenState();
}

class _AiTutorScreenState extends ConsumerState<AiTutorScreen> {
  bool _paintReady = false;
  bool _booting = true;
  bool _preferGuided = true;
  bool _basicBusy = false;
  Map<String, dynamic>? _today;
  late TutorFocusMaterial _focus;
  List<TutorFocusMaterial> _starters = TutorFocusMaterial.catalog;

  LearnLoopClient _loop() => LearnLoopClient(
        apiBaseUrl: ref.read(learningSettingsProvider).resolvedCloudApiBaseUrl,
        authToken: ref.read(authSessionProvider).accessToken,
      );

  GuidedLessonClient _guided() => GuidedLessonClient(
        apiBaseUrl: ref.read(learningSettingsProvider).resolvedCloudApiBaseUrl,
        authToken: ref.read(authSessionProvider).accessToken,
      );

  @override
  void initState() {
    super.initState();
    _focus = TutorFocusMaterial.resolve(
      materialId: widget.materialId,
      materialType: widget.materialType,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() => _paintReady = true);
      // Confirmed tutor home shows the left rail; expand if previously hidden.
      unawaited(_ensureSidebarExpanded());
      unawaited(_boot());
    });
  }

  /// Expand rail and re-assert after SharedPreferences may load a saved collapse.
  Future<void> _ensureSidebarExpanded() async {
    final SidebarCollapsedNotifier notifier =
        ref.read(sidebarCollapsedProvider.notifier);
    await notifier.setCollapsed(false);
    // Prefs load is async; a second pass wins the race without touching PadScaffold.
    await Future<void>.delayed(const Duration(milliseconds: 120));
    if (!mounted) return;
    await notifier.setCollapsed(false);
  }

  Future<void> _boot() async {
    setState(() => _booting = true);
    try {
      final List<Future<void>> jobs = <Future<void>>[
        () async {
          try {
            final List<Map<String, dynamic>> scripts =
                await _guided().listScripts();
            if (scripts.isEmpty) return;
            final List<TutorFocusMaterial> next = <TutorFocusMaterial>[];
            for (final Map<String, dynamic> row in scripts) {
              final String mid = '${row['material_id'] ?? ''}'.trim();
              final String mtype = '${row['material_type'] ?? ''}'.trim();
              final String title = '${row['title'] ?? ''}'.trim();
              if (mid.isEmpty || mtype.isEmpty) continue;
              next.add(
                TutorFocusMaterial(
                  materialType: mtype,
                  materialId: mid,
                  label: title.isEmpty ? '$mtype · $mid' : title,
                ),
              );
            }
            if (next.isNotEmpty) {
              _starters = next;
              final bool stillValid = next.any(
                (TutorFocusMaterial m) =>
                    m.materialId == _focus.materialId &&
                    m.materialType == _focus.materialType,
              );
              if (!stillValid && widget.materialId.trim().isEmpty) {
                _focus = next.first;
              }
            }
          } catch (_) {}
        }(),
        () async {
          try {
            _today = await _loop().today();
          } catch (_) {}
        }(),
      ];
      await Future.wait(jobs);
    } finally {
      if (mounted) setState(() => _booting = false);
    }
  }

  Future<void> _refreshToday() async {
    try {
      final Map<String, dynamic> today = await _loop().today();
      if (!mounted) return;
      setState(() => _today = today);
    } catch (_) {}
  }

  void _openSession({bool guidedFirst = true}) {
    final Uri uri = Uri(
      path: '/ai-tutor/session',
      queryParameters: <String, String>{
        'material': _focus.materialId,
        'type': _focus.materialType,
        if (guidedFirst) 'mode': 'guided' else 'mode': 'ask',
      },
    );
    unawaited(context.push(uri.toString()));
  }

  Future<void> _startTodayBasicLesson() async {
    if (_basicBusy) return;
    final String token = ref.read(authSessionProvider).accessToken.trim();
    if (token.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先登录后再开始今日基础课')),
      );
      return;
    }
    setState(() => _basicBusy = true);
    try {
      final Map<String, dynamic> lesson = await _loop().createBasicLesson(
        materialType: _focus.materialType,
        materialId: _focus.materialId,
        words: <String>[_focus.materialId],
        extraContext: _focus.label,
        withTts: true,
      );
      final String scriptId =
          '${lesson['script_id'] ?? lesson['lesson_id'] ?? ''}'.trim();
      if (!mounted) return;
      if (scriptId.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('基础课生成失败，请稍后重试')),
        );
        return;
      }
      await showGuidedLessonLayer(
        context,
        materialType: _focus.materialType,
        materialId: _focus.materialId,
        scriptId: scriptId,
      );
      if (!mounted) return;
      await _refreshToday();
    } catch (e) {
      if (!mounted) return;
      final String msg = '$e'.contains('402') || '$e'.contains('quota')
          ? '评测服务暂未开通或今日次数已用完，请稍后重试'
          : '基础课暂不可用，请稍后重试';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    } finally {
      if (mounted) setState(() => _basicBusy = false);
    }
  }

  void _openMaterials() {
    unawaited(
      context.push(
        Uri(
          path: '/ai-tutor/materials',
          queryParameters: <String, String>{
            'material': _focus.materialId,
            'type': _focus.materialType,
          },
        ).toString(),
      ).then((Object? result) {
        if (!mounted || result is! TutorFocusMaterial) return;
        setState(() => _focus = result);
      }),
    );
  }

  double _todayProgress() {
    final Map<String, dynamic> t = _today ?? const <String, dynamic>{};
    final bool guided = t['guided_done'] == true;
    final bool tutor = t['tutor_done'] == true;
    if (guided && tutor) return 1.0;
    if (guided || tutor) return 0.6;
    final int nodes = (t['dh_nodes'] as num?)?.toInt() ?? 0;
    if (nodes > 0) return 0.35;
    return 0.0;
  }

  @override
  Widget build(BuildContext context) {
    if (!_paintReady) {
      return const TabSwitchPlaceholder(
        destination: AppNavDestination.aiTutor,
        title: '导师',
      );
    }

    final DigitalHumanPersona persona =
        ref.watch(learningSettingsProvider).selectedDigitalHuman;
    final CoachExplainStyle style = ref.watch(coachExplainStyleProvider);
    final String personaName =
        tutorPersonaDisplayName(persona.id, persona.displayName);
    final String styleLabel =
        style.speaksChinese ? '中文老师' : '纯外教';

    return PadScaffold(
      currentDestination: AppNavDestination.aiTutor,
      showContinueLearning: false,
      backgroundColor: AppDesignTokens.softWhite,
      body: ColoredBox(
        color: AppDesignTokens.softWhite,
        child: SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (_booting)
                LinearProgressIndicator(
                  minHeight: 2,
                  color: AppDesignTokens.navAccent,
                  backgroundColor: AppDesignTokens.softGray,
                ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                  children: <Widget>[
                    const ShellTopChrome(
                      searchHint: '搜索视频',
                      filesLabeled: true,
                    ),
                    Text(
                      '导师 · 数字人',
                      style: TextStyle(
                        color: AppDesignTokens.textPrimary,
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '同一素材 · 精讲跟读 + 文字答疑',
                      style: TextStyle(
                        color: AppDesignTokens.textSecondary,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 16),
                    _HeroCard(
                      persona: persona,
                      personaName: personaName,
                      styleLabel: styleLabel,
                      focus: _focus,
                      preferGuided: _preferGuided,
                      onToggleMode: (bool guided) {
                        setState(() => _preferGuided = guided);
                      },
                      onChangeFocus: _openMaterials,
                      onStart: () => _openSession(guidedFirst: _preferGuided),
                      onStartBasic: _basicBusy
                          ? null
                          : () => unawaited(_startTodayBasicLesson()),
                      basicBusy: _basicBusy,
                    ),
                    const SizedBox(height: 14),
                    _TodayLoopStrip(
                      today: _today,
                      onRefresh: _refreshToday,
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: _MiniActionCard(
                            title: '换形象 / 讲法',
                            subtitle: '$personaName · $styleLabel',
                            imageAsset: persona.assetPath,
                            onTap: () => unawaited(
                              context.push('/home/config'),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _MiniActionCard(
                            title: '拍照识词',
                            subtitle: '同一形象讲词根',
                            imageAsset: persona.assetPath,
                            icon: Icons.photo_camera_outlined,
                            onTap: () => unawaited(
                              context.push('/ai-tutor/photo'),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    _TodayProgressBar(progress: _todayProgress()),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeroCard extends StatelessWidget {
  const _HeroCard({
    required this.persona,
    required this.personaName,
    required this.styleLabel,
    required this.focus,
    required this.preferGuided,
    required this.onToggleMode,
    required this.onChangeFocus,
    required this.onStart,
    this.onStartBasic,
    this.basicBusy = false,
  });

  final DigitalHumanPersona persona;
  final String personaName;
  final String styleLabel;
  final TutorFocusMaterial focus;
  final bool preferGuided;
  final ValueChanged<bool> onToggleMode;
  final VoidCallback onChangeFocus;
  final VoidCallback onStart;
  final VoidCallback? onStartBasic;
  final bool basicBusy;

  @override
  Widget build(BuildContext context) {
    // Phone landscape / foldables: side-by-side like the confirmed mock.
    // Portrait phones still stack, but keep a taller avatar stage.
    final Size size = MediaQuery.sizeOf(context);
    final bool wide = size.width >= 600;
    final Widget avatar = _AvatarStage(
      assetPath: persona.assetPath,
      personaName: personaName,
      styleLabel: styleLabel,
    );
    final Widget panel = _FocusPanel(
      focus: focus,
      preferGuided: preferGuided,
      onToggleMode: onToggleMode,
      onChangeFocus: onChangeFocus,
      onStart: onStart,
      onStartBasic: onStartBasic,
      basicBusy: basicBusy,
    );

    return Container(
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppDesignTokens.borderGray),
        boxShadow: AppDesignTokens.toyCardShadow,
      ),
      clipBehavior: Clip.antiAlias,
      child: wide
          ? IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Expanded(flex: 5, child: avatar),
                  Expanded(flex: 6, child: panel),
                ],
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                SizedBox(
                  height: (size.height * 0.28).clamp(200.0, 280.0),
                  child: avatar,
                ),
                panel,
              ],
            ),
    );
  }
}

class _AvatarStage extends StatelessWidget {
  const _AvatarStage({
    required this.assetPath,
    required this.personaName,
    required this.styleLabel,
  });

  final String assetPath;
  final String personaName;
  final String styleLabel;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        ColoredBox(color: AppDesignTokens.softGray),
        Image.asset(
          assetPath,
          fit: BoxFit.cover,
          alignment: const Alignment(0, -0.2),
          errorBuilder: (BuildContext context, Object error, StackTrace? st) {
            return ColoredBox(
              color: AppDesignTokens.navAccentSoft,
              child: Icon(
                Icons.person_rounded,
                size: 72,
                color: AppDesignTokens.navAccent,
              ),
            );
          },
        ),
        Positioned(
          left: 12,
          top: 12,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: AppDesignTokens.navAccent,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              '当前形象 · $personaName',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
        Positioned(
          left: 12,
          top: 44,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Text(
              '$styleLabel · 可改',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _FocusPanel extends StatelessWidget {
  const _FocusPanel({
    required this.focus,
    required this.preferGuided,
    required this.onToggleMode,
    required this.onChangeFocus,
    required this.onStart,
    this.onStartBasic,
    this.basicBusy = false,
  });

  final TutorFocusMaterial focus;
  final bool preferGuided;
  final ValueChanged<bool> onToggleMode;
  final VoidCallback onChangeFocus;
  final VoidCallback onStart;
  final VoidCallback? onStartBasic;
  final bool basicBusy;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            '今日焦点素材',
            style: TextStyle(
              color: AppDesignTokens.textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '精讲跟读与文字答疑共用同一焦点',
            style: TextStyle(
              color: AppDesignTokens.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            '当前焦点素材',
            style: TextStyle(
              color: AppDesignTokens.navAccent,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          InkWell(
            onTap: onChangeFocus,
            borderRadius: BorderRadius.circular(12),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              decoration: BoxDecoration(
                color: AppDesignTokens.softWhite,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppDesignTokens.borderGray),
              ),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      focus.label,
                      style: TextStyle(
                        color: AppDesignTokens.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: AppDesignTokens.textSecondary,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              Expanded(
                child: _ModeChip(
                  label: '精讲跟读',
                  selected: preferGuided,
                  onTap: () => onToggleMode(true),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _ModeChip(
                  label: '文字答疑',
                  selected: !preferGuided,
                  onTap: () => onToggleMode(false),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: basicBusy ? null : onStartBasic,
              style: FilledButton.styleFrom(
                backgroundColor: AppDesignTokens.navAccent,
                foregroundColor: AppDesignTokens.onAccent,
                disabledBackgroundColor:
                    AppDesignTokens.navAccent.withValues(alpha: 0.45),
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: Text(
                basicBusy ? '正在生成今日基础课…' : '开始今日基础课',
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              onPressed: onStart,
              style: OutlinedButton.styleFrom(
                foregroundColor: AppDesignTokens.textPrimary,
                side: BorderSide(color: AppDesignTokens.borderGray),
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: Text(
                preferGuided ? '素材精讲跟读' : '文字答疑',
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '基础课：云端一次生成课件 → 数字人逐段讲解跟读。精讲/答疑仍锚定同一焦点素材。',
            style: TextStyle(
              color: AppDesignTokens.textSecondary,
              fontSize: 11,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }
}

class _ModeChip extends StatelessWidget {
  const _ModeChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppDesignTokens.navAccent : AppDesignTokens.softGray,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: selected
                  ? AppDesignTokens.onAccent
                  : AppDesignTokens.textPrimary,
              fontWeight: FontWeight.w700,
              fontSize: 13,
            ),
          ),
        ),
      ),
    );
  }
}

class _TodayLoopStrip extends StatelessWidget {
  const _TodayLoopStrip({required this.today, required this.onRefresh});

  final Map<String, dynamic>? today;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    final Map<String, dynamic> t = today ?? const <String, dynamic>{};
    final bool guided = t['guided_done'] == true;
    final bool tutor = t['tutor_done'] == true;
    final int nodes = (t['dh_nodes'] as num?)?.toInt() ?? 0;
    final int sessions = (t['dh_sessions'] as num?)?.toInt() ?? 0;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppDesignTokens.borderGray),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Wrap(
              spacing: 10,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                Text(
                  '今日学习环',
                  style: TextStyle(
                    color: AppDesignTokens.textPrimary,
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                  ),
                ),
                _LoopNode(label: '精讲', done: guided),
                _LoopNode(label: '答疑', done: tutor),
                _LoopNode(label: '节点 $nodes', done: nodes > 0),
                _LoopNode(label: '会话 $sessions', done: sessions > 0),
              ],
            ),
          ),
          IconButton(
            tooltip: '刷新今日',
            onPressed: () => unawaited(onRefresh()),
            icon: Icon(
              Icons.refresh_rounded,
              size: 20,
              color: AppDesignTokens.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _LoopNode extends StatelessWidget {
  const _LoopNode({required this.label, required this.done});

  final String label;
  final bool done;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: done
            ? AppDesignTokens.navAccent.withValues(alpha: 0.18)
            : AppDesignTokens.softGray,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        done ? '$label ✓' : label,
        style: TextStyle(
          color: done ? AppDesignTokens.navAccent : AppDesignTokens.textSecondary,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _MiniActionCard extends StatelessWidget {
  const _MiniActionCard({
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.imageAsset,
    this.icon,
  });

  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final String? imageAsset;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppDesignTokens.appWhite,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppDesignTokens.borderGray),
          ),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      style: TextStyle(
                        color: AppDesignTokens.textPrimary,
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppDesignTokens.textSecondary,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (imageAsset != null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.asset(
                    imageAsset!,
                    width: 40,
                    height: 40,
                    fit: BoxFit.cover,
                    errorBuilder:
                        (BuildContext context, Object error, StackTrace? st) {
                      return Container(
                        width: 40,
                        height: 40,
                        color: AppDesignTokens.navAccentSoft,
                        child: Icon(
                          icon ?? Icons.person,
                          color: AppDesignTokens.navAccent,
                          size: 20,
                        ),
                      );
                    },
                  ),
                )
              else
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: AppDesignTokens.navAccentSoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    icon ?? Icons.chevron_right,
                    color: AppDesignTokens.navAccent,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TodayProgressBar extends StatelessWidget {
  const _TodayProgressBar({required this.progress});

  final double progress;

  @override
  Widget build(BuildContext context) {
    final int pct = (progress.clamp(0.0, 1.0) * 100).round();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          '今日完成度 $pct%',
          style: TextStyle(
            color: AppDesignTokens.textSecondary,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: progress.clamp(0.0, 1.0),
            minHeight: 8,
            color: AppDesignTokens.navAccent,
            backgroundColor: AppDesignTokens.softGray,
          ),
        ),
      ],
    );
  }
}
