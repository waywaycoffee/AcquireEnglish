import 'dart:async';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../digital_human/data/digital_human_catalog.dart';
import '../../digital_human/data/live_scene_camera.dart';
import '../../digital_human/presentation/widgets/coach_avatar_stage.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../shared/presentation/app_orientation.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../domain/liveclass_sample_lesson.dart';
import '../domain/tutor_focus_material.dart';

/// Args for the live-class player (left board · right DH · right self cam).
class TutorLiveclassArgs {
  const TutorLiveclassArgs({this.lesson});

  /// When null, uses [sampleFilmBorrowLesson].
  final LiveclassLesson? lesson;
}

/// Design-confirmed AI 直播课: landscape classroom, no jump-back to source media.
class AiTutorLiveclassScreen extends ConsumerStatefulWidget {
  const AiTutorLiveclassScreen({
    this.args = const TutorLiveclassArgs(),
    super.key,
  });

  final TutorLiveclassArgs args;

  static const String route = '/ai-tutor/liveclass';

  @override
  ConsumerState<AiTutorLiveclassScreen> createState() =>
      _AiTutorLiveclassScreenState();
}

class _AiTutorLiveclassScreenState extends ConsumerState<AiTutorLiveclassScreen>
    with SingleTickerProviderStateMixin {
  late final LiveclassLesson _lesson =
      widget.args.lesson ?? sampleFilmBorrowLesson;
  late final AnimationController _pulse;
  final LiveSceneCamera _cam = LiveSceneCamera();

  /// -1 lobby · 0..n-1 scenes · n done
  int _index = -1;
  bool _camReady = false;
  String? _camError;
  bool _micHeld = false;
  int? _quizPick;
  bool _quizRevealed = false;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);
    unawaited(unlockFullscreenLandscapeOrientation());
    unawaited(_startCam());
  }

  Future<void> _startCam() async {
    try {
      await _cam.start(prefer: CameraLensDirection.front);
      if (!mounted) {
        await _cam.stop();
        return;
      }
      setState(() {
        _camReady = _cam.isReady;
        _camError = _cam.isReady ? null : '摄像头未就绪';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _camReady = false;
        _camError = '无法打开前置摄像头';
      });
    }
  }

  @override
  void dispose() {
    unawaited(_cam.stop());
    _pulse.dispose();
    unawaited(lockPortraitOrientation());
    super.dispose();
  }

  bool get _inClass => _index >= 0 && _index < _lesson.scenes.length;
  bool get _done => _index >= _lesson.scenes.length;
  LiveclassScene? get _scene =>
      _inClass ? _lesson.scenes[_index] : null;

  void _enterClass() {
    setState(() {
      _index = 0;
      _quizPick = null;
      _quizRevealed = false;
      _micHeld = false;
    });
  }

  void _prev() {
    if (_index <= 0) return;
    setState(() {
      _index -= 1;
      _quizPick = null;
      _quizRevealed = false;
      _micHeld = false;
    });
  }

  void _next() {
    if (_index < 0) {
      _enterClass();
      return;
    }
    if (_index >= _lesson.scenes.length) return;
    setState(() {
      _index += 1;
      _quizPick = null;
      _quizRevealed = false;
      _micHeld = false;
    });
  }

  Color _kindColor(String kind) {
    switch (kind) {
      case 'shadow':
        return AppDesignTokens.brandGreen;
      case 'quiz':
        return AppDesignTokens.yellow;
      case 'summary':
        return const Color(0xFFD2BBFF);
      default:
        return AppDesignTokens.brandTeal;
    }
  }

  String _kindLabel(String kind) {
    switch (kind) {
      case 'shadow':
        return '跟读';
      case 'quiz':
        return '练习';
      case 'summary':
        return '小结';
      default:
        return '讲解';
    }
  }

  @override
  Widget build(BuildContext context) {
    final Size size = MediaQuery.sizeOf(context);
    final bool landscape = size.width > size.height;
    final DigitalHumanPersona persona =
        ref.watch(learningSettingsProvider).selectedDigitalHuman;
    final String personaName =
        tutorPersonaDisplayName(persona.id, persona.displayName);

    return Scaffold(
      backgroundColor: AppDesignTokens.softWhite,
      body: SafeArea(
        child: landscape
            ? _buildClassroom(persona, personaName)
            : _buildRotateGate(),
      ),
    );
  }

  Widget _buildRotateGate() {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              IconButton(
                onPressed: () => context.pop(),
                icon: Icon(
                  Icons.arrow_back_ios_new_rounded,
                  color: AppDesignTokens.textPrimary,
                ),
              ),
              Text(
                'AI 直播课',
                style: TextStyle(
                  color: AppDesignTokens.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const Spacer(),
              Text(
                '竖屏提示',
                style: TextStyle(
                  color: AppDesignTokens.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const Spacer(),
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: AppDesignTokens.appWhite,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppDesignTokens.borderGray),
            ),
            child: Column(
              children: <Widget>[
                Icon(
                  Icons.screen_rotation_rounded,
                  size: 48,
                  color: AppDesignTokens.navAccent,
                ),
                const SizedBox(height: 16),
                Text(
                  '请横屏上课',
                  style: TextStyle(
                    color: AppDesignTokens.textPrimary,
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '左：图文课程大屏\n右上数字人 · 右下你的摄像头',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppDesignTokens.textSecondary,
                    fontSize: 14,
                    height: 1.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  'Pad / 横屏为正式上课形态',
                  style: TextStyle(
                    color: AppDesignTokens.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          const Spacer(),
        ],
      ),
    );
  }

  Widget _buildClassroom(DigitalHumanPersona persona, String personaName) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      child: Column(
        children: <Widget>[
          _TopBar(
            title: _lesson.title,
            step: _index < 0
                ? '准备中'
                : _done
                    ? '${_lesson.scenes.length} / ${_lesson.scenes.length}'
                    : '${_index + 1} / ${_lesson.scenes.length}',
            live: _inClass,
            onBack: () => context.pop(),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Expanded(flex: 7, child: _buildBoard()),
                const SizedBox(width: 10),
                Expanded(
                  flex: 3,
                  child: Column(
                    children: <Widget>[
                      Expanded(
                        flex: 5,
                        child: _DhPane(
                          persona: persona,
                          personaName: personaName,
                          speaking: _inClass &&
                              (_scene?.kind == 'explain' ||
                                  _scene?.kind == 'summary'),
                          pulse: _pulse,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Expanded(
                        flex: 5,
                        child: _SelfCamPane(
                          ready: _camReady,
                          error: _camError,
                          controller: _cam.controller,
                          micActive: _micHeld,
                          hint: _selfHint(),
                          onMicDown: _scene?.kind == 'shadow'
                              ? () => setState(() => _micHeld = true)
                              : null,
                          onMicUp: _scene?.kind == 'shadow'
                              ? () => setState(() => _micHeld = false)
                              : null,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          _BottomDock(
            secondary: _done ? '再听一遍' : '退出课堂',
            onSecondary: () {
              if (_done) {
                setState(() {
                  _index = -1;
                  _quizPick = null;
                  _quizRevealed = false;
                });
                return;
              }
              context.pop();
            },
            tertiary: _inClass ? '上一幕' : null,
            onTertiary: _inClass && _index > 0 ? _prev : null,
            primary: _primaryLabel(),
            onPrimary: _onPrimary,
          ),
        ],
      ),
    );
  }

  String _selfHint() {
    if (_micHeld) return '出镜跟读中';
    if (_scene?.kind == 'shadow') return '按住麦克风跟读';
    if (_scene?.kind == 'quiz') return '答题中';
    if (_done) return '本课完成';
    if (_index < 0) return '检查摄像头与麦克风';
    return '听讲中 · 摄像头待命';
  }

  String _primaryLabel() {
    if (_index < 0) return '进入直播课堂';
    if (_done) return '结束直播课';
    final LiveclassScene s = _scene!;
    if (s.kind == 'summary') return '完成今日一节课';
    if (s.kind == 'shadow') return '下一幕';
    if (s.kind == 'quiz') {
      return _quizRevealed ? '下一幕 · 小结' : '下一幕';
    }
    return '下一幕 · ${_kindLabel(_lesson.scenes[math.min(_index + 1, _lesson.scenes.length - 1)].kind)}';
  }

  void _onPrimary() {
    if (_done) {
      context.pop();
      return;
    }
    _next();
  }

  Widget _buildBoard() {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xFF0B0E14),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppDesignTokens.borderGray),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _BoardChrome(
              kindLabel: _index < 0
                  ? '预告'
                  : _done
                      ? '小结'
                      : _kindLabel(_scene!.kind),
              kindColor: _index < 0
                  ? AppDesignTokens.brandTeal
                  : _done
                      ? const Color(0xFFD2BBFF)
                      : _kindColor(_scene!.kind),
              subtitle: _lesson.boardKind == 'novel'
                  ? '课程大屏 · 小说插图'
                  : '课程大屏 · 影视截图',
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
                child: _index < 0
                    ? _LobbyBoard(lesson: _lesson)
                    : _done
                        ? _DoneBoard(lesson: _lesson)
                        : _SceneBoard(
                            lesson: _lesson,
                            scene: _scene!,
                            sceneIndex: _index,
                            quizPick: _quizPick,
                            quizRevealed: _quizRevealed,
                            onQuizPick: (int i) {
                              setState(() {
                                _quizPick = i;
                                _quizRevealed = true;
                              });
                            },
                          ),
              ),
            ),
            if (_inClass) _TransportBar(onPrev: _prev, onNext: _next),
          ],
        ),
      ),
    );
  }
}

// ── Top / bottom chrome ────────────────────────────────────────────────

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.title,
    required this.step,
    required this.live,
    required this.onBack,
  });

  final String title;
  final String step;
  final bool live;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppDesignTokens.borderGray),
      ),
      child: Row(
        children: <Widget>[
          IconButton(
            onPressed: onBack,
            icon: Icon(
              Icons.chevron_left_rounded,
              color: AppDesignTokens.textPrimary,
            ),
          ),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppDesignTokens.textPrimary,
                fontWeight: FontWeight.w800,
                fontSize: 15,
              ),
            ),
          ),
          if (live)
            Container(
              margin: const EdgeInsets.only(right: 10),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: AppDesignTokens.navAccentSoft,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppDesignTokens.navAccent),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: AppDesignTokens.navAccent,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'LIVE',
                    style: TextStyle(
                      color: AppDesignTokens.navAccent,
                      fontWeight: FontWeight.w800,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
          Text(
            step,
            style: TextStyle(
              color: AppDesignTokens.textSecondary,
              fontWeight: FontWeight.w700,
              fontSize: 13,
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
    );
  }
}

class _BottomDock extends StatelessWidget {
  const _BottomDock({
    required this.primary,
    required this.onPrimary,
    required this.secondary,
    required this.onSecondary,
    this.tertiary,
    this.onTertiary,
  });

  final String primary;
  final VoidCallback onPrimary;
  final String secondary;
  final VoidCallback onSecondary;
  final String? tertiary;
  final VoidCallback? onTertiary;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 52,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppDesignTokens.borderGray),
      ),
      child: Row(
        children: <Widget>[
          TextButton(
            onPressed: onSecondary,
            child: Text(
              secondary,
              style: TextStyle(
                color: AppDesignTokens.textSecondary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (tertiary != null) ...<Widget>[
            const SizedBox(width: 6),
            OutlinedButton(
              onPressed: onTertiary,
              style: OutlinedButton.styleFrom(
                foregroundColor: AppDesignTokens.textPrimary,
                side: BorderSide(color: AppDesignTokens.borderGray),
              ),
              child: Text(tertiary!),
            ),
          ],
          const Spacer(),
          FilledButton(
            onPressed: onPrimary,
            style: FilledButton.styleFrom(
              backgroundColor: AppDesignTokens.navAccent,
              foregroundColor: AppDesignTokens.onAccent,
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: Text(
              primary,
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }
}

class _BoardChrome extends StatelessWidget {
  const _BoardChrome({
    required this.kindLabel,
    required this.kindColor,
    required this.subtitle,
  });

  final String kindLabel;
  final Color kindColor;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      color: AppDesignTokens.appWhite,
      child: Row(
        children: <Widget>[
          Text(
            kindLabel,
            style: TextStyle(
              color: kindColor,
              fontWeight: FontWeight.w800,
              fontSize: 13,
            ),
          ),
          const SizedBox(width: 10),
          Text(
            subtitle,
            style: TextStyle(
              color: AppDesignTokens.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const Spacer(),
          Text(
            '共享画面',
            style: TextStyle(
              color: AppDesignTokens.brandTeal,
              fontWeight: FontWeight.w700,
              fontSize: 11,
            ),
          ),
        ],
      ),
    );
  }
}

class _TransportBar extends StatelessWidget {
  const _TransportBar({required this.onPrev, required this.onNext});

  final VoidCallback onPrev;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 40,
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: AppDesignTokens.softGray,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: <Widget>[
          TextButton(
            onPressed: onPrev,
            child: Text(
              '◀  上一幕',
              style: TextStyle(
                color: AppDesignTokens.textSecondary,
                fontWeight: FontWeight.w700,
                fontSize: 12,
              ),
            ),
          ),
          const Spacer(),
          Text(
            '课堂推进',
            style: TextStyle(
              color: AppDesignTokens.textPrimary,
              fontWeight: FontWeight.w700,
              fontSize: 12,
            ),
          ),
          const Spacer(),
          TextButton(
            onPressed: onNext,
            child: Text(
              '下一幕  ▶',
              style: TextStyle(
                color: AppDesignTokens.navAccent,
                fontWeight: FontWeight.w800,
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Board bodies ───────────────────────────────────────────────────────

class _LobbyBoard extends StatelessWidget {
  const _LobbyBoard({required this.lesson});

  final LiveclassLesson lesson;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          '配图从哪来？',
          style: TextStyle(
            color: AppDesignTokens.textPrimary,
            fontSize: 18,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '看过的片取截图当板书 · 上课中不跳回原片',
          style: TextStyle(
            color: AppDesignTokens.textSecondary,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: Row(
            children: <Widget>[
              Expanded(
                child: _FilmStillCard(
                  sourceLabel: lesson.sourceLabel,
                  caption: "I'd like to borrow…",
                  badge: '影视截图',
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    color: AppDesignTokens.appWhite,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppDesignTokens.borderGray),
                  ),
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        lesson.title,
                        style: TextStyle(
                          color: AppDesignTokens.textPrimary,
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '样例课 · ${lesson.scenes.length} 幕',
                        style: TextStyle(
                          color: AppDesignTokens.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                      const Spacer(),
                      ...lesson.scenes.take(4).map(
                            (LiveclassScene s) => Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Text(
                                '· ${_kindLabelStatic(s.kind)}  ${s.title}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: AppDesignTokens.textPrimary,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: AppDesignTokens.appWhite,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppDesignTokens.borderGray),
          ),
          child: Text(
            '真正上课：只按幕推进（讲解 / 跟读 / 练习 / 小结），截图不作播放器。',
            style: TextStyle(
              color: AppDesignTokens.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }

  static String _kindLabelStatic(String kind) {
    switch (kind) {
      case 'shadow':
        return '跟读';
      case 'quiz':
        return '练习';
      case 'summary':
        return '小结';
      default:
        return '讲解';
    }
  }
}

class _DoneBoard extends StatelessWidget {
  const _DoneBoard({required this.lesson});

  final LiveclassLesson lesson;

  @override
  Widget build(BuildContext context) {
    final List<LiveclassWordCard> cards = lesson.scenes
        .where((LiveclassScene s) => s.kind == 'summary')
        .expand((LiveclassScene s) => s.wordCards)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          '今天带走词卡',
          style: TextStyle(
            color: AppDesignTokens.textPrimary,
            fontSize: 20,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '配图仍挂回片源截图当板书 · 不跳原片',
          style: TextStyle(
            color: AppDesignTokens.textSecondary,
            fontSize: 12,
          ),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: Row(
            children: <Widget>[
              for (int i = 0; i < cards.length; i++) ...<Widget>[
                if (i > 0) const SizedBox(width: 10),
                Expanded(child: _WordPoster(card: cards[i])),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),
        Text(
          '样例课完成 · 不扣额度',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: AppDesignTokens.textSecondary,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _SceneBoard extends StatelessWidget {
  const _SceneBoard({
    required this.lesson,
    required this.scene,
    required this.sceneIndex,
    required this.quizPick,
    required this.quizRevealed,
    required this.onQuizPick,
  });

  final LiveclassLesson lesson;
  final LiveclassScene scene;
  final int sceneIndex;
  final int? quizPick;
  final bool quizRevealed;
  final ValueChanged<int> onQuizPick;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _PhasePills(scenes: lesson.scenes, active: sceneIndex),
        const SizedBox(height: 10),
        Expanded(
          child: switch (scene.kind) {
            'quiz' => _QuizBody(
                lesson: lesson,
                scene: scene,
                quizPick: quizPick,
                quizRevealed: quizRevealed,
                onQuizPick: onQuizPick,
              ),
            'summary' => _SummaryBody(scene: scene),
            'shadow' => _ShadowBody(lesson: lesson, scene: scene),
            _ => _ExplainBody(lesson: lesson, scene: scene),
          },
        ),
      ],
    );
  }
}

class _PhasePills extends StatelessWidget {
  const _PhasePills({required this.scenes, required this.active});

  final List<LiveclassScene> scenes;
  final int active;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: <Widget>[
          for (int i = 0; i < scenes.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: i == active
                    ? AppDesignTokens.selectedSurface
                    : AppDesignTokens.softGray,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: i <= active
                      ? AppDesignTokens.brandTeal
                      : AppDesignTokens.borderGray,
                ),
              ),
              child: Text(
                _label(scenes[i].kind),
                style: TextStyle(
                  color: i <= active
                      ? AppDesignTokens.brandTeal
                      : AppDesignTokens.textSecondary,
                  fontWeight: FontWeight.w800,
                  fontSize: 11,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _label(String kind) {
    switch (kind) {
      case 'shadow':
        return '跟读';
      case 'quiz':
        return '练习';
      case 'summary':
        return '小结';
      default:
        return '讲解';
    }
  }
}

class _ExplainBody extends StatelessWidget {
  const _ExplainBody({required this.lesson, required this.scene});

  final LiveclassLesson lesson;
  final LiveclassScene scene;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Expanded(
          flex: 5,
          child: Column(
            children: <Widget>[
              Expanded(
                child: _FilmStillCard(
                  sourceLabel: lesson.sourceLabel,
                  caption: scene.boardCaption.isEmpty
                      ? scene.demoText
                      : scene.boardCaption,
                  badge: '课堂板书 · 影视截图',
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '截图只作课堂板书 · 不能点进原片',
                style: TextStyle(
                  color: AppDesignTokens.textSecondary,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          flex: 5,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                scene.title,
                style: TextStyle(
                  color: AppDesignTokens.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                scene.narration,
                style: TextStyle(
                  color: AppDesignTokens.textSecondary,
                  fontSize: 13,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 10),
              ...scene.wordCards.map(
                (LiveclassWordCard c) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _InlineWordCard(card: c),
                ),
              ),
              const Spacer(),
              if (scene.demoText.isNotEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppDesignTokens.infoSoft,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppDesignTokens.brandTeal),
                  ),
                  child: Text(
                    scene.demoText,
                    style: TextStyle(
                      color: AppDesignTokens.brandTeal,
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ShadowBody extends StatelessWidget {
  const _ShadowBody({required this.lesson, required this.scene});

  final LiveclassLesson lesson;
  final LiveclassScene scene;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Expanded(
          child: Row(
            children: <Widget>[
              Expanded(
                flex: 4,
                child: _FilmStillCard(
                  sourceLabel: lesson.sourceLabel,
                  caption: scene.demoText,
                  badge: '课堂板书',
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 5,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '跟片中这句',
                      style: TextStyle(
                        color: AppDesignTokens.brandGreen,
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      scene.demoText,
                      style: TextStyle(
                        color: AppDesignTokens.textPrimary,
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '看截图口型 · 右下出镜\n截图当板书 · 不跳原片',
                      style: TextStyle(
                        color: AppDesignTokens.textSecondary,
                        fontSize: 12,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: scene.wordCards
              .map(
                (LiveclassWordCard c) => Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: AppDesignTokens.appWhite,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: c.gloss == '重点'
                          ? AppDesignTokens.navAccent
                          : AppDesignTokens.borderGray,
                    ),
                  ),
                  child: Text(
                    c.word,
                    style: TextStyle(
                      color: c.gloss == '重点'
                          ? AppDesignTokens.navAccent
                          : AppDesignTokens.textPrimary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              )
              .toList(),
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppDesignTokens.successSoft,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppDesignTokens.brandGreen),
          ),
          child: Text(
            '按住右下麦克风跟读 · 松手结束（样例课本地示意，暂不送评）',
            style: TextStyle(
              color: AppDesignTokens.textPrimary,
              fontWeight: FontWeight.w700,
              fontSize: 12,
            ),
          ),
        ),
      ],
    );
  }
}

class _QuizBody extends StatelessWidget {
  const _QuizBody({
    required this.lesson,
    required this.scene,
    required this.quizPick,
    required this.quizRevealed,
    required this.onQuizPick,
  });

  final LiveclassLesson lesson;
  final LiveclassScene scene;
  final int? quizPick;
  final bool quizRevealed;
  final ValueChanged<int> onQuizPick;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Expanded(
          flex: 4,
          child: _FilmStillCard(
            sourceLabel: lesson.sourceLabel,
            caption: scene.boardCaption,
            badge: '影视截图出题',
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          flex: 6,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                scene.title,
                style: TextStyle(
                  color: AppDesignTokens.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                scene.quizPrompt,
                style: TextStyle(
                  color: AppDesignTokens.textSecondary,
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: GridView.builder(
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: 2.6,
                  ),
                  itemCount: scene.quizOptions.length,
                  itemBuilder: (BuildContext context, int i) {
                    final LiveclassQuizOption o = scene.quizOptions[i];
                    final bool picked = quizPick == i;
                    final bool showOk = quizRevealed && o.correct;
                    final bool showBad = quizRevealed && picked && !o.correct;
                    final Color border = showOk
                        ? AppDesignTokens.brandGreen
                        : showBad
                            ? AppDesignTokens.dangerText
                            : AppDesignTokens.borderGray;
                    return InkWell(
                      onTap: quizRevealed ? null : () => onQuizPick(i),
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        decoration: BoxDecoration(
                          color: showOk
                              ? AppDesignTokens.successSoft
                              : AppDesignTokens.appWhite,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: border, width: 1.5),
                        ),
                        child: Row(
                          children: <Widget>[
                            CircleAvatar(
                              radius: 14,
                              backgroundColor: showOk
                                  ? AppDesignTokens.brandGreen
                                  : AppDesignTokens.softGray,
                              child: Text(
                                showOk ? '✓' : o.letter,
                                style: TextStyle(
                                  color: showOk
                                      ? Colors.black
                                      : AppDesignTokens.textPrimary,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    o.word,
                                    style: TextStyle(
                                      color: AppDesignTokens.textPrimary,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  Text(
                                    o.gloss,
                                    style: TextStyle(
                                      color: AppDesignTokens.textSecondary,
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              if (quizRevealed)
                Text(
                  (quizPick != null &&
                          scene.quizOptions[quizPick!].correct)
                      ? '答对了 · 下一幕进入小结'
                      : '再看一眼板书再选',
                  style: TextStyle(
                    color: AppDesignTokens.brandGreen,
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SummaryBody extends StatelessWidget {
  const _SummaryBody({required this.scene});

  final LiveclassScene scene;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          scene.title,
          style: TextStyle(
            color: AppDesignTokens.textPrimary,
            fontSize: 20,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: Row(
            children: <Widget>[
              for (int i = 0; i < scene.wordCards.length; i++) ...<Widget>[
                if (i > 0) const SizedBox(width: 10),
                Expanded(child: _WordPoster(card: scene.wordCards[i])),
              ],
            ],
          ),
        ),
        Text(
          scene.narration,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: AppDesignTokens.textSecondary,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

// ── Shared visual bits ─────────────────────────────────────────────────

class _FilmStillCard extends StatelessWidget {
  const _FilmStillCard({
    required this.sourceLabel,
    required this.caption,
    required this.badge,
  });

  final String sourceLabel;
  final String caption;
  final String badge;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: CustomPaint(
        painter: _FilmStillPainter(
          sourceLabel: sourceLabel,
          caption: caption,
          badge: badge,
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _FilmStillPainter extends CustomPainter {
  _FilmStillPainter({
    required this.sourceLabel,
    required this.caption,
    required this.badge,
  });

  final String sourceLabel;
  final String caption;
  final String badge;

  @override
  void paint(Canvas canvas, Size size) {
    final Rect rect = Offset.zero & size;
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(14)),
      Paint()..color = const Color(0xFF0A0A0A),
    );
    final double band = math.max(16, size.height * 0.1);
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, band), Paint()..color = Colors.black);
    canvas.drawRect(
      Rect.fromLTWH(0, size.height - band, size.width, band),
      Paint()..color = Colors.black,
    );
    canvas.drawRect(
      Rect.fromLTWH(0, band, size.width, size.height - 2 * band),
      Paint()..color = const Color(0xFF2A2430),
    );
    // warm lamp
    canvas.drawCircle(
      Offset(size.width * 0.22, band + 28),
      28,
      Paint()..color = const Color(0xFF5A4030),
    );
    // two people
    final double cy = size.height * 0.52;
    canvas.drawCircle(
      Offset(size.width * 0.38, cy - 28),
      16,
      Paint()..color = const Color(0xFFC4A484),
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(size.width * 0.38, cy + 10),
        width: 36,
        height: 48,
      ),
      Paint()..color = const Color(0xFF3D5A80),
    );
    canvas.drawCircle(
      Offset(size.width * 0.62, cy - 26),
      16,
      Paint()..color = const Color(0xFFE0B090),
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(size.width * 0.62, cy + 10),
        width: 36,
        height: 48,
      ),
      Paint()..color = const Color(0xFF6B3A4A),
    );
    // book prop
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(size.width * 0.5, cy + 8),
          width: 22,
          height: 28,
        ),
        const Radius.circular(2),
      ),
      Paint()..color = const Color(0xFFD4C4A0),
    );

    final TextPainter badgeTp = TextPainter(
      text: TextSpan(
        text: badge,
        style: const TextStyle(
          color: Color(0xFF4DBAF0),
          fontSize: 10,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final RRect badgeBg = RRect.fromRectAndRadius(
      Rect.fromLTWH(10, band + 8, badgeTp.width + 16, 22),
      const Radius.circular(8),
    );
    canvas.drawRRect(badgeBg, Paint()..color = const Color(0xFF1C2A3A));
    badgeTp.paint(canvas, Offset(18, band + 12));

    final TextPainter titleTp = TextPainter(
      text: TextSpan(
        text: '课堂画面 · $sourceLabel',
        style: const TextStyle(
          color: Color(0xFF9AA0AE),
          fontSize: 10,
          fontWeight: FontWeight.w600,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: size.width - 20);
    titleTp.paint(canvas, Offset(10, (band - titleTp.height) / 2));

    final TextPainter cap = TextPainter(
      text: TextSpan(
        text: caption,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: size.width - 40);
    final double cx = (size.width - cap.width) / 2;
    final double cyCap = size.height - band - 28;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(cx - 10, cyCap - 4, cap.width + 20, cap.height + 8),
        const Radius.circular(6),
      ),
      Paint()..color = Colors.black,
    );
    cap.paint(canvas, Offset(cx, cyCap));
  }

  @override
  bool shouldRepaint(covariant _FilmStillPainter oldDelegate) =>
      oldDelegate.caption != caption ||
      oldDelegate.sourceLabel != sourceLabel ||
      oldDelegate.badge != badge;
}

class _InlineWordCard extends StatelessWidget {
  const _InlineWordCard({required this.card});

  final LiveclassWordCard card;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppDesignTokens.infoSoft,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppDesignTokens.brandTeal),
      ),
      child: Row(
        children: <Widget>[
          CircleAvatar(
            radius: 16,
            backgroundColor: AppDesignTokens.appWhite,
            child: Text(
              card.glyph.isEmpty
                  ? (card.word.isEmpty ? '·' : card.word[0])
                  : card.glyph,
              style: TextStyle(
                color: AppDesignTokens.brandTeal,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  card.word,
                  style: TextStyle(
                    color: AppDesignTokens.textPrimary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  card.gloss,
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
    );
  }
}

class _WordPoster extends StatelessWidget {
  const _WordPoster({required this.card});

  final LiveclassWordCard card;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppDesignTokens.purpleLight,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFD2BBFF)),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          CircleAvatar(
            radius: 28,
            backgroundColor: AppDesignTokens.appWhite,
            child: Text(
              card.glyph.isEmpty ? '·' : card.glyph,
              style: const TextStyle(
                color: Color(0xFFD2BBFF),
                fontWeight: FontWeight.w800,
                fontSize: 22,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            card.word,
            style: TextStyle(
              color: AppDesignTokens.textPrimary,
              fontWeight: FontWeight.w800,
              fontSize: 16,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            card.gloss,
            style: TextStyle(
              color: AppDesignTokens.textSecondary,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}

class _DhPane extends StatelessWidget {
  const _DhPane({
    required this.persona,
    required this.personaName,
    required this.speaking,
    required this.pulse,
  });

  final DigitalHumanPersona persona;
  final String personaName;
  final bool speaking;
  final Animation<double> pulse;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppDesignTokens.navAccentSoft,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppDesignTokens.borderGray),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          CoachAvatarStage(
            pulse: pulse,
            speaking: speaking,
            listening: !speaking,
            label: '数字人 · $personaName',
            displayName: personaName,
            imageAsset: persona.assetPath,
            spriteAsset:
                persona.hasCartoonAtlas ? persona.cartoonAssetPath : null,
          ),
          Positioned(
            left: 10,
            top: 10,
            child: Text(
              '数字人 · $personaName',
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
                fontSize: 12,
                shadows: <Shadow>[Shadow(blurRadius: 6, color: Colors.black54)],
              ),
            ),
          ),
          if (speaking)
            Positioned(
              right: 10,
              top: 10,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: AppDesignTokens.navAccent,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Text(
                  '讲解中',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SelfCamPane extends StatelessWidget {
  const _SelfCamPane({
    required this.ready,
    required this.error,
    required this.controller,
    required this.micActive,
    required this.hint,
    this.onMicDown,
    this.onMicUp,
  });

  final bool ready;
  final String? error;
  final CameraController? controller;
  final bool micActive;
  final String hint;
  final VoidCallback? onMicDown;
  final VoidCallback? onMicUp;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF1A2230),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppDesignTokens.borderGray),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          if (ready && controller != null)
            FittedBox(
              fit: BoxFit.cover,
              child: SizedBox(
                width: controller!.value.previewSize?.height ?? 240,
                height: controller!.value.previewSize?.width ?? 320,
                child: CameraPreview(controller!),
              ),
            )
          else
            Center(
              child: Text(
                error ?? '正在打开摄像头…',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppDesignTokens.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          Positioned(
            left: 10,
            top: 10,
            child: Text(
              '我',
              style: TextStyle(
                color: AppDesignTokens.primaryBlue,
                fontWeight: FontWeight.w800,
                fontSize: 12,
                shadows: const <Shadow>[
                  Shadow(blurRadius: 6, color: Colors.black54),
                ],
              ),
            ),
          ),
          Positioned(
            right: 10,
            top: 10,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: micActive
                    ? AppDesignTokens.successSoft
                    : AppDesignTokens.softGray.withValues(alpha: 0.85),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: micActive
                      ? AppDesignTokens.brandGreen
                      : AppDesignTokens.borderGray,
                ),
              ),
              child: Text(
                micActive ? '跟读中' : (ready ? '摄像头开' : '摄像头'),
                style: TextStyle(
                  color: micActive
                      ? AppDesignTokens.brandGreen
                      : AppDesignTokens.textSecondary,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
          Positioned(
            left: 10,
            right: 10,
            bottom: 10,
            child: Column(
              children: <Widget>[
                if (onMicDown != null)
                  GestureDetector(
                    onTapDown: (_) => onMicDown?.call(),
                    onTapUp: (_) => onMicUp?.call(),
                    onTapCancel: onMicUp,
                    child: Container(
                      width: 54,
                      height: 54,
                      decoration: BoxDecoration(
                        color: AppDesignTokens.navAccent,
                        shape: BoxShape.circle,
                        boxShadow: AppDesignTokens.toyCardShadow,
                      ),
                      child: const Icon(
                        Icons.mic_rounded,
                        color: Colors.white,
                      ),
                    ),
                  ),
                const SizedBox(height: 6),
                Text(
                  hint,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 11,
                    shadows: <Shadow>[
                      Shadow(blurRadius: 6, color: Colors.black54),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
