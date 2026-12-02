import 'dart:async';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../digital_human/data/digital_human_catalog.dart';
import '../../digital_human/data/live_scene_camera.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../shared/presentation/app_orientation.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../domain/liveclass_sample_lesson.dart';
import '../domain/tutor_focus_material.dart';

/// Args for the live-class player (left dialogue · right DH · right self cam).
class TutorLiveclassArgs {
  const TutorLiveclassArgs({
    this.lesson,
    this.preferNovelSample = false,
  });

  /// When null, uses film or novel sample based on [preferNovelSample].
  final LiveclassLesson? lesson;
  final bool preferNovelSample;
}

/// Design-confirmed 数字人精讲: dialogue stream + embedded blackboard cards.
///
/// Canonical layouts only:
/// - film still board (`boardKind == film`)
/// - novel illustration board (`boardKind == novel`)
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
  late final LiveclassLesson _lesson = widget.args.lesson ??
      (widget.args.preferNovelSample
          ? sampleNovelPrinceLesson
          : sampleFilmBorrowLesson);
  late final AnimationController _pulse;
  bool _pulseWanted = false;
  final LiveSceneCamera _cam = LiveSceneCamera();
  final ScrollController _chatScroll = ScrollController();

  /// Start in class (lobby frame deprecated).
  int _index = 0;
  bool _camReady = false;
  String? _camError;
  bool _micHeld = false;
  int? _quizPick;
  bool _quizRevealed = false;
  int _boardVariant = 0;
  String? _userReply;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );
    unawaited(unlockFullscreenLandscapeOrientation());
    unawaited(_startCam());
  }

  void _syncPulse({required bool speaking}) {
    if (speaking) {
      if (!_pulse.isAnimating) _pulse.repeat(reverse: true);
      return;
    }
    if (_pulse.isAnimating) {
      _pulse.stop();
      _pulse.value = 0;
    }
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
    } catch (_) {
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
    _chatScroll.dispose();
    unawaited(lockPortraitOrientation());
    super.dispose();
  }

  bool get _done => _index >= _lesson.scenes.length;
  LiveclassScene? get _scene =>
      _done ? null : _lesson.scenes[_index.clamp(0, _lesson.scenes.length - 1)];

  void _next() {
    if (_index >= _lesson.scenes.length) return;
    setState(() {
      _index += 1;
      _quizPick = null;
      _quizRevealed = false;
      _micHeld = false;
      _userReply = null;
    });
    _scrollChatToEnd();
  }

  void _replay() {
    setState(() {
      _quizPick = null;
      _quizRevealed = false;
      _micHeld = false;
      _userReply = null;
      if (_lesson.isNovelBoard) {
        _boardVariant = (_boardVariant + 1) % 3;
      }
    });
    _scrollChatToEnd();
  }

  void _scrollChatToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_chatScroll.hasClients) return;
      _chatScroll.animateTo(
        _chatScroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOut,
      );
    });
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
                '数字人精讲',
                style: TextStyle(
                  color: AppDesignTokens.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const Spacer(),
          Icon(
            Icons.screen_rotation_rounded,
            size: 64,
            color: AppDesignTokens.navAccent,
          ),
          const SizedBox(height: 16),
          Text(
            '请横屏进入对话课堂',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AppDesignTokens.textPrimary,
              fontSize: 20,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '左对话问答 · 右数字人与摄像头',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AppDesignTokens.textSecondary,
              fontWeight: FontWeight.w600,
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
            step: _done
                ? '${_lesson.scenes.length} / ${_lesson.scenes.length}'
                : '${_index + 1} / ${_lesson.scenes.length}',
            live: !_done,
            onBack: () => context.pop(),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Expanded(flex: 7, child: _buildDialoguePane()),
                const SizedBox(width: 10),
                Expanded(
                  flex: 3,
                  child: Column(
                    children: <Widget>[
                      Expanded(
                        flex: 5,
                        child: Builder(
                          builder: (BuildContext context) {
                            final bool dhSpeaking = !_done &&
                                (_scene?.kind == 'explain' ||
                                    _scene?.kind == 'summary');
                            if (dhSpeaking != _pulseWanted) {
                              _pulseWanted = dhSpeaking;
                              WidgetsBinding.instance.addPostFrameCallback((_) {
                                if (mounted) {
                                  _syncPulse(speaking: _pulseWanted);
                                }
                              });
                            }
                            return _DhPane(
                              persona: persona,
                              personaName: personaName,
                              speaking: dhSpeaking,
                              pulse: _pulse,
                            );
                          },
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
                  _index = 0;
                  _quizPick = null;
                  _quizRevealed = false;
                  _userReply = null;
                });
                return;
              }
              context.pop();
            },
            tertiary: _done
                ? null
                : (_lesson.isNovelBoard ? '换一张插图' : '重播本段'),
            onTertiary: _done ? null : _replay,
            primary: _primaryLabel(),
            onPrimary: _onPrimary,
          ),
        ],
      ),
    );
  }

  String _selfHint() {
    if (_micHeld) return '出镜跟读中';
    if (_scene?.kind == 'shadow') return '按住说话跟读';
    if (_scene?.kind == 'quiz') return '答题中';
    if (_done) return '本课完成';
    return '听讲中 · 摄像头待命';
  }

  String _primaryLabel() {
    if (_done) return '结束直播课';
    final LiveclassScene s = _scene!;
    if (s.kind == 'summary') return '完成今日一节课';
    if (s.kind == 'shadow') return '下一幕 · 跟读完成';
    if (s.kind == 'quiz') {
      return _quizRevealed ? '下一幕 · 小结' : '下一幕';
    }
    final int next = math.min(_index + 1, _lesson.scenes.length - 1);
    return '下一幕 · ${_kindLabel(_lesson.scenes[next].kind)}';
  }

  void _onPrimary() {
    if (_done) {
      context.pop();
      return;
    }
    _next();
  }

  Widget _buildDialoguePane() {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppDesignTokens.borderGray),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _DialogueChrome(
              kindLabel: _done ? '小结' : _kindLabel(_scene!.kind),
              kindColor: _done
                  ? const Color(0xFFD2BBFF)
                  : (_scene!.kind == 'shadow'
                      ? AppDesignTokens.brandGreen
                      : AppDesignTokens.brandTeal),
              subtitle: _lesson.isNovelBoard
                  ? '对话精讲 · 小说插图穿插'
                  : '对话精讲 · 影视截图穿插',
            ),
            Expanded(
              child: ListView(
                controller: _chatScroll,
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
                children: _buildChatItems(),
              ),
            ),
            _HoldToSpeakBar(
              active: _micHeld,
              hint: _lesson.isNovelBoard
                  ? '可以说中文，老师会帮你落到英文'
                  : '按住说话，老师在听',
              enabled: !_done &&
                  (_scene?.kind == 'shadow' || _scene?.kind == 'quiz'),
              onDown: () => setState(() {
                _micHeld = true;
                if (_lesson.isNovelBoard) {
                  _userReply = '所以 tame 是建立羁绊？';
                } else if (_scene?.demoText.isNotEmpty ?? false) {
                  _userReply = 'Sure, you can borrow it.';
                } else {
                  _userReply = 'I see.';
                }
              }),
              onUp: () => setState(() => _micHeld = false),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildChatItems() {
    if (_done) {
      final LiveclassScene? last = _lesson.scenes.isEmpty
          ? null
          : _lesson.scenes.last;
      return <Widget>[
        _AiBubble(
          text: last?.narration ?? '今天先到这里。带走词卡，下节课继续。',
          accent: const Color(0xFFD2BBFF),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: (last?.wordCards ?? const <LiveclassWordCard>[])
              .map(
                (LiveclassWordCard c) => Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: AppDesignTokens.purpleLight,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFD2BBFF)),
                  ),
                  child: Text(
                    '${c.word}  ${c.gloss}',
                    style: TextStyle(
                      color: AppDesignTokens.textPrimary,
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                  ),
                ),
              )
              .toList(),
        ),
      ];
    }

    final LiveclassScene scene = _scene!;
    final List<Widget> items = <Widget>[
      _AiBubble(text: scene.narration),
      const SizedBox(height: 10),
      _BlackboardCard(
        boardKind: _lesson.boardKind,
        sourceLabel: _lesson.sourceLabel,
        caption: scene.boardCaption.isEmpty
            ? scene.demoText
            : scene.boardCaption,
        variant: _boardVariant,
      ),
      const SizedBox(height: 6),
      Text(
        _lesson.isNovelBoard ? '插图作板书，点不进原书' : '截图作板书，点不进原片',
        style: TextStyle(
          color: AppDesignTokens.textSecondary,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    ];

    if (scene.demoText.isNotEmpty && scene.kind != 'quiz') {
      items.addAll(<Widget>[
        const SizedBox(height: 10),
        _AiBubble(
          text: scene.kind == 'shadow'
              ? '跟读这句：${scene.demoText}'
              : (scene.wordCards.isNotEmpty
                  ? '${scene.wordCards.first.word}：${scene.wordCards.first.gloss.isEmpty ? scene.demoText : scene.wordCards.first.gloss}'
                  : scene.demoText),
          accent: scene.kind == 'shadow'
              ? AppDesignTokens.brandGreen
              : AppDesignTokens.brandTeal,
        ),
      ]);
    }

    if (scene.kind == 'quiz') {
      items.addAll(<Widget>[
        const SizedBox(height: 10),
        _AiBubble(
          text: scene.quizPrompt.isEmpty ? scene.narration : scene.quizPrompt,
          accent: AppDesignTokens.yellow,
        ),
        const SizedBox(height: 10),
        ...List<Widget>.generate(scene.quizOptions.length, (int i) {
          final LiveclassQuizOption o = scene.quizOptions[i];
          final bool picked = _quizPick == i;
          final bool showOk = _quizRevealed && o.correct;
          final bool showBad = _quizRevealed && picked && !o.correct;
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: InkWell(
              onTap: _quizRevealed
                  ? null
                  : () => setState(() {
                        _quizPick = i;
                        _quizRevealed = true;
                        _userReply = '${o.letter}. ${o.word}';
                      }),
              borderRadius: BorderRadius.circular(12),
              child: Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: showOk
                      ? AppDesignTokens.successSoft
                      : AppDesignTokens.softGray,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: showOk
                        ? AppDesignTokens.brandGreen
                        : showBad
                            ? AppDesignTokens.dangerText
                            : AppDesignTokens.borderGray,
                  ),
                ),
                child: Text(
                  '${o.letter}. ${o.word}  ·  ${o.gloss}',
                  style: TextStyle(
                    color: AppDesignTokens.textPrimary,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
              ),
            ),
          );
        }),
      ]);
    }

    if (_userReply != null && _userReply!.isNotEmpty) {
      items.addAll(<Widget>[
        const SizedBox(height: 10),
        _UserBubble(text: _userReply!),
        const SizedBox(height: 10),
        _AiBubble(
          text: scene.kind == 'shadow'
              ? '很好。继续下一幕，我们把用法练扎实。'
              : (_quizRevealed
                  ? ((_quizPick != null &&
                          scene.quizOptions[_quizPick!].correct)
                      ? '答对了，下一幕进入小结。'
                      : '再看板书想一想，然后下一幕。')
                  : '收到。我们继续。'),
          accent: AppDesignTokens.brandGreen,
        ),
      ]);
    } else if (scene.kind == 'shadow') {
      items.addAll(<Widget>[
        const SizedBox(height: 10),
        _AiBubble(
          text: '按住下方「按住」开口跟读，右下摄像头会出镜。',
          accent: AppDesignTokens.brandGreen,
        ),
      ]);
    }

    return items;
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
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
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
                borderRadius: BorderRadius.circular(20),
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

class _DialogueChrome extends StatelessWidget {
  const _DialogueChrome({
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
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: AppDesignTokens.softGray.withValues(alpha: 0.55),
        border: Border(
          bottom: BorderSide(color: AppDesignTokens.borderGray),
        ),
      ),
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
          Expanded(
            child: Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppDesignTokens.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Text(
            '对话流',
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

class _HoldToSpeakBar extends StatelessWidget {
  const _HoldToSpeakBar({
    required this.active,
    required this.hint,
    required this.enabled,
    required this.onDown,
    required this.onUp,
  });

  final bool active;
  final String hint;
  final bool enabled;
  final VoidCallback onDown;
  final VoidCallback onUp;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 52,
      margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: AppDesignTokens.softGray,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppDesignTokens.borderGray),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              hint,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppDesignTokens.textSecondary,
                fontWeight: FontWeight.w600,
                fontSize: 12,
              ),
            ),
          ),
          GestureDetector(
            onTapDown: enabled ? (_) => onDown() : null,
            onTapUp: enabled ? (_) => onUp() : null,
            onTapCancel: enabled ? onUp : null,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              decoration: BoxDecoration(
                color: enabled
                    ? (active
                        ? AppDesignTokens.brandGreen
                        : AppDesignTokens.navAccent)
                    : AppDesignTokens.borderGray,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                active ? '松开' : '按住',
                style: TextStyle(
                  color: AppDesignTokens.onAccent,
                  fontWeight: FontWeight.w800,
                  fontSize: 13,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Dialogue bubbles + blackboard ──────────────────────────────────────

class _AiBubble extends StatelessWidget {
  const _AiBubble({
    required this.text,
    this.accent,
  });

  final String text;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final Color edge = accent ?? AppDesignTokens.brandTeal;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        CircleAvatar(
          radius: 14,
          backgroundColor: AppDesignTokens.navAccentSoft,
          child: Text(
            '爱',
            style: TextStyle(
              color: AppDesignTokens.navAccent,
              fontWeight: FontWeight.w800,
              fontSize: 11,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            decoration: BoxDecoration(
              color: AppDesignTokens.softGray.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: edge.withValues(alpha: 0.55)),
            ),
            child: Text(
              text,
              style: TextStyle(
                color: AppDesignTokens.textPrimary,
                fontSize: 13,
                height: 1.45,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _UserBubble extends StatelessWidget {
  const _UserBubble({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 420),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: AppDesignTokens.navAccentSoft,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppDesignTokens.navAccent),
        ),
        child: Text(
          text,
          style: TextStyle(
            color: AppDesignTokens.textPrimary,
            fontSize: 13,
            height: 1.4,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class _BlackboardCard extends StatelessWidget {
  const _BlackboardCard({
    required this.boardKind,
    required this.sourceLabel,
    required this.caption,
    required this.variant,
  });

  final String boardKind;
  final String sourceLabel;
  final String caption;
  final int variant;

  @override
  Widget build(BuildContext context) {
    final bool novel = boardKind == 'novel';
    return AspectRatio(
      aspectRatio: 16 / 9,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: CustomPaint(
          painter: novel
              ? _NovelStillPainter(
                  sourceLabel: sourceLabel,
                  caption: caption,
                  variant: variant,
                )
              : _FilmStillPainter(
                  sourceLabel: sourceLabel,
                  caption: caption,
                ),
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}

class _FilmStillPainter extends CustomPainter {
  _FilmStillPainter({
    required this.sourceLabel,
    required this.caption,
  });

  final String sourceLabel;
  final String caption;

  @override
  void paint(Canvas canvas, Size size) {
    final Rect rect = Offset.zero & size;
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(14)),
      Paint()..color = const Color(0xFF0A0A0A),
    );
    final double band = math.max(16, size.height * 0.1);
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, band),
      Paint()..color = Colors.black,
    );
    canvas.drawRect(
      Rect.fromLTWH(0, size.height - band, size.width, band),
      Paint()..color = Colors.black,
    );
    canvas.drawRect(
      Rect.fromLTWH(0, band, size.width, size.height - 2 * band),
      Paint()..color = const Color(0xFF2A2430),
    );
    canvas.drawCircle(
      Offset(size.width * 0.22, band + 28),
      28,
      Paint()..color = const Color(0xFF5A4030),
    );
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
      text: const TextSpan(
        text: '来自你看过的影视截图',
        style: TextStyle(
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
        text: sourceLabel,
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
      oldDelegate.caption != caption || oldDelegate.sourceLabel != sourceLabel;
}

class _NovelStillPainter extends CustomPainter {
  _NovelStillPainter({
    required this.sourceLabel,
    required this.caption,
    required this.variant,
  });

  final String sourceLabel;
  final String caption;
  final int variant;

  @override
  void paint(Canvas canvas, Size size) {
    final Rect rect = Offset.zero & size;
    final List<Color> skies = <Color>[
      const Color(0xFF1B3A4B),
      const Color(0xFF2A3348),
      const Color(0xFF243628),
    ];
    canvas.drawRect(rect, Paint()..color = skies[variant % skies.length]);
    // wheat field
    canvas.drawRect(
      Rect.fromLTWH(0, size.height * 0.55, size.width, size.height * 0.45),
      Paint()..color = const Color(0xFFC4A35A),
    );
    for (int i = 0; i < 18; i++) {
      final double x = size.width * (0.05 + i * 0.05);
      canvas.drawLine(
        Offset(x, size.height * 0.58),
        Offset(x + 4, size.height * 0.92),
        Paint()
          ..color = const Color(0xFF8B6914)
          ..strokeWidth = 2,
      );
    }
    // little prince
    final Offset prince = Offset(size.width * 0.35, size.height * 0.48);
    canvas.drawCircle(prince.translate(0, -22), 14, Paint()..color = const Color(0xFFE8C4A0));
    canvas.drawOval(
      Rect.fromCenter(center: prince, width: 28, height: 40),
      Paint()..color = const Color(0xFF3D6B8A),
    );
    // fox
    final Offset fox = Offset(size.width * 0.62, size.height * 0.58);
    canvas.drawOval(
      Rect.fromCenter(center: fox, width: 46, height: 28),
      Paint()..color = const Color(0xFFD2691E),
    );
    canvas.drawCircle(fox.translate(-14, -8), 10, Paint()..color = const Color(0xFFE07A2F));
    canvas.drawCircle(fox.translate(16, 2), 6, Paint()..color = const Color(0xFFD2691E));

    final TextPainter badgeTp = TextPainter(
      text: const TextSpan(
        text: '来自小说插图检索',
        style: TextStyle(
          color: Color(0xFFD2BBFF),
          fontSize: 10,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final RRect badgeBg = RRect.fromRectAndRadius(
      Rect.fromLTWH(10, 10, badgeTp.width + 16, 22),
      const Radius.circular(8),
    );
    canvas.drawRRect(badgeBg, Paint()..color = const Color(0xFF2A2438));
    badgeTp.paint(canvas, const Offset(18, 14));

    final TextPainter foot = TextPainter(
      text: TextSpan(
        text: sourceLabel.isEmpty ? caption : sourceLabel,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: size.width - 24);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          10,
          size.height - 34,
          foot.width + 16,
          24,
        ),
        const Radius.circular(8),
      ),
      Paint()..color = const Color(0x99000000),
    );
    foot.paint(canvas, Offset(18, size.height - 28));
  }

  @override
  bool shouldRepaint(covariant _NovelStillPainter oldDelegate) =>
      oldDelegate.caption != caption ||
      oldDelegate.sourceLabel != sourceLabel ||
      oldDelegate.variant != variant;
}

// ── Right panes: DH circle + cam 3:4 ───────────────────────────────────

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
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: AppDesignTokens.navAccentSoft,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppDesignTokens.borderGray),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  '数字人 · $personaName',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppDesignTokens.textPrimary,
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                  ),
                ),
              ),
              if (speaking)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppDesignTokens.navAccent,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '讲解中',
                    style: TextStyle(
                      color: AppDesignTokens.onAccent,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
            ],
          ),
          Expanded(
            child: Center(
              child: LayoutBuilder(
                builder: (BuildContext context, BoxConstraints c) {
                  final double side = math
                      .min(c.maxWidth, c.maxHeight)
                      .clamp(72.0, 220.0);
                  return AnimatedBuilder(
                    animation: pulse,
                    builder: (BuildContext context, Widget? child) {
                      final double scale =
                          speaking ? 1.0 + pulse.value * 0.02 : 1.0;
                      return Transform.scale(scale: scale, child: child);
                    },
                    child: SizedBox.square(
                      dimension: side,
                      // Contract: 1:1 → ClipOval → BoxFit.cover (never stretch).
                      child: ClipOval(
                        child: Image.asset(
                          persona.assetPath,
                          fit: BoxFit.cover,
                          alignment: const Alignment(0, -0.15),
                          errorBuilder: (
                            BuildContext context,
                            Object error,
                            StackTrace? st,
                          ) {
                            return ColoredBox(
                              color: AppDesignTokens.appWhite,
                              child: Center(
                                child: Text(
                                  personaName,
                                  style: TextStyle(
                                    color: AppDesignTokens.navAccent,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 18,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          Text(
            '中文老师 · 可换形象',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AppDesignTokens.textSecondary,
              fontSize: 11,
              fontWeight: FontWeight.w600,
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
  });

  final bool ready;
  final String? error;
  final CameraController? controller;
  final bool micActive;
  final String hint;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppDesignTokens.borderGray),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(
                '我',
                style: TextStyle(
                  color: AppDesignTokens.textPrimary,
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: micActive
                      ? AppDesignTokens.successSoft
                      : AppDesignTokens.softGray,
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
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: Center(
              child: AspectRatio(
                // Contract: fixed 3:4 → ClipRRect → BoxFit.cover (never stretch).
                aspectRatio: 3 / 4,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: ColoredBox(
                    color: const Color(0xFF1A2230),
                    child: ready && controller != null
                        ? LayoutBuilder(
                            builder:
                                (BuildContext context, BoxConstraints c) {
                              final Size? preview =
                                  controller!.value.previewSize;
                              final double pw = preview?.height ?? 240;
                              final double ph = preview?.width ?? 320;
                              return FittedBox(
                                fit: BoxFit.cover,
                                clipBehavior: Clip.hardEdge,
                                child: SizedBox(
                                  width: pw,
                                  height: ph,
                                  child: CameraPreview(controller!),
                                ),
                              );
                            },
                          )
                        : Center(
                            child: Padding(
                              padding: const EdgeInsets.all(8),
                              child: Text(
                                error ?? '正在打开摄像头…',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: AppDesignTokens.textSecondary,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 11,
                                ),
                              ),
                            ),
                          ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            hint,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: AppDesignTokens.textSecondary,
              fontWeight: FontWeight.w700,
              fontSize: 11,
            ),
          ),
        ],
      ),
    );
  }
}
