import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../authentication/presentation/auth_session.dart';
import '../../digital_human/data/digital_human_catalog.dart';
import '../../digital_human/presentation/guided_lesson_layer.dart';
import '../../learn_loop/data/learn_loop_client.dart';
import '../../navigation/presentation/navigation_destination.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../domain/tutor_focus_material.dart';

class _ChatTurn {
  const _ChatTurn({required this.role, required this.text});
  final String role; // user | assistant | system
  final String text;
}

/// Fused session: DH stage + chat (Pencil confirm-ai-tutor-session-v2).
/// Quiet hierarchy: one coral CTA, outline chips, unboxed chat.
/// Actions: 精讲 / 追问 / 开口 only — no 学习目标.
class AiTutorSessionScreen extends ConsumerStatefulWidget {
  const AiTutorSessionScreen({
    this.materialId = '',
    this.materialType = '',
    this.initialMode = 'guided',
    super.key,
  });

  final String materialId;
  final String materialType;

  /// `guided` | `ask`
  final String initialMode;

  @override
  ConsumerState<AiTutorSessionScreen> createState() =>
      _AiTutorSessionScreenState();
}

class _AiTutorSessionScreenState extends ConsumerState<AiTutorSessionScreen>
    with SingleTickerProviderStateMixin {
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final List<_ChatTurn> _turns = <_ChatTurn>[];

  late TutorFocusMaterial _focus;
  late List<TutorFocusMaterial> _chips;
  late AnimationController _pulse;
  String? _tutorSessionId;
  bool _busy = false;
  bool _askMode = false;
  bool _stagePaused = false;
  int _nodeIndex = 2;
  static const int _nodeTotal = 4;

  LearnLoopClient _loop() => LearnLoopClient(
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
    _chips = <TutorFocusMaterial>[
      _focus,
      ...TutorFocusMaterial.catalog.where(
        (TutorFocusMaterial m) => m.materialId != _focus.materialId,
      ),
    ].take(3).toList(growable: false);
    _askMode = widget.initialMode.trim() == 'ask';
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat(reverse: true);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_boot());
    });
  }

  @override
  void dispose() {
    _pulse.dispose();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _boot() async {
    try {
      final Map<String, dynamic> started = await _loop().startTutorSession(
        materialId: _focus.materialId,
        intent: _focus.materialType,
      );
      _tutorSessionId = '${started['session_id'] ?? ''}'.trim();
    } catch (_) {}

    if (!mounted) return;
    setState(() {
      _turns
        ..clear()
        ..add(
          _ChatTurn(
            role: 'assistant',
            text: _askMode
                ? '已锚定 ${_focus.focusLine}。你可以追问用法、对比近义或求例句。'
                : '${_focus.materialId} = ${_focus.subtitle.isEmpty ? '核心用法见精讲层' : _focus.subtitle}。'
                    '例如：It turns out she was right. 请跟读。',
          ),
        );
      if (!_askMode) {
        _turns.add(
          const _ChatTurn(
            role: 'system',
            text: '已进入精讲层 · 可随时切回文字答疑',
          ),
        );
      }
    });

    if (!_askMode) {
      // Soft-start guided overlay so home→session keeps DH+精讲 fused.
      await Future<void>.delayed(const Duration(milliseconds: 350));
      if (mounted) await _openGuided(announce: false);
    }
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent + 80,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _send([String? preset]) async {
    final String text = (preset ?? _input.text).trim();
    if (text.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _askMode = true;
      _turns.add(_ChatTurn(role: 'user', text: text));
    });
    _input.clear();
    _scrollToEnd();

    final List<Map<String, String>> history = _turns
        .where((_ChatTurn t) => t.role == 'user' || t.role == 'assistant')
        .map(
          (_ChatTurn t) => <String, String>{
            'role': t.role,
            'content': t.text,
          },
        )
        .toList(growable: false);

    try {
      final Map<String, dynamic> res = await _loop().askTutor(
        message: text,
        sessionId: _tutorSessionId ?? '',
        materialId: _focus.materialId,
        materialType: _focus.materialType,
        history: history.length > 1
            ? history.sublist(0, history.length - 1)
            : const <Map<String, String>>[],
      );
      final String reply = '${res['reply'] ?? ''}'.trim();
      final String sid = '${res['session_id'] ?? ''}'.trim();
      if (sid.isNotEmpty) _tutorSessionId = sid;
      if (!mounted) return;
      setState(() {
        _turns.add(
          _ChatTurn(
            role: 'assistant',
            text: reply.isEmpty ? '评测服务暂未开通，请稍后重试。' : reply,
          ),
        );
        _busy = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _turns.add(
          const _ChatTurn(
            role: 'assistant',
            text: '评测服务暂未开通或网络异常，请稍后重试。也可先继续精讲跟读。',
          ),
        );
        _busy = false;
      });
    }
    _scrollToEnd();
  }

  Future<void> _openGuided({bool announce = true}) async {
    await showGuidedLessonLayer(
      context,
      materialType: _focus.materialType,
      materialId: _focus.materialId,
    );
    if (!mounted) return;
    setState(() {
      _askMode = false;
      _nodeIndex = (_nodeIndex % _nodeTotal) + 1;
      if (announce) {
        _turns.add(
          const _ChatTurn(
            role: 'system',
            text: '刚才是一轮语音互动课 · 可以继续开口聊，或让我再带你练一句',
          ),
        );
      }
    });
    _scrollToEnd();
  }

  Future<void> _startVoiceChallenge() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await _loop().saveQuizItem(
        sourceMaterialId: _focus.materialId,
        stem: '开口互动：向导师解释「${_focus.materialId}」并用它说一句生活里的英文。',
        answer: _focus.materialId,
        itemType: 'open',
      );
      if (!mounted) return;
      setState(() {
        _turns.add(
          _ChatTurn(
            role: 'assistant',
            text: '来，像上课一样开口：用自己的话跟我解释「${_focus.materialId}」，'
                '再造一句你会真用到的英文。别当试卷，说给我听就行。',
          ),
        );
        _busy = false;
      });
      await _openGuided(announce: false);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _turns.add(
          const _ChatTurn(
            role: 'assistant',
            text: '这轮互动暂时开不了，请先登录后再试。我们仍可以继续语音聊。',
          ),
        );
      });
    }
    _scrollToEnd();
  }

  void _selectChip(TutorFocusMaterial item) {
    if (item.materialId == _focus.materialId) return;
    setState(() {
      _focus = item;
      _turns.add(
        _ChatTurn(role: 'system', text: '已切换共用焦点：${item.label}'),
      );
    });
    _scrollToEnd();
  }

  @override
  Widget build(BuildContext context) {
    final DigitalHumanPersona persona =
        ref.watch(learningSettingsProvider).selectedDigitalHuman;
    final String personaName =
        tutorPersonaDisplayName(persona.id, persona.displayName);

    return PadScaffold(
      currentDestination: AppNavDestination.aiTutor,
      showContinueLearning: false,
      backgroundColor: AppDesignTokens.softWhite,
      body: ColoredBox(
        color: AppDesignTokens.softWhite,
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 16, 0),
                child: Row(
                  children: <Widget>[
                    IconButton(
                      tooltip: '返回',
                      onPressed: () {
                        if (context.canPop()) {
                          context.pop();
                        } else {
                          context.go('/ai-tutor');
                        }
                      },
                      icon: Icon(
                        Icons.arrow_back_ios_new_rounded,
                        size: 18,
                        color: AppDesignTokens.textPrimary,
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            '导师 · 数字人',
                            style: TextStyle(
                              color: AppDesignTokens.textPrimary,
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            '焦点： ${_focus.focusLine}',
                            style: TextStyle(
                              color: AppDesignTokens.textSecondary,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: _DhStage(
                  pulse: _pulse,
                  assetPath: persona.assetPath,
                  personaName: personaName,
                  focus: _focus,
                  nodeIndex: _nodeIndex,
                  nodeTotal: _nodeTotal,
                  paused: _stagePaused,
                  onTogglePause: () {
                    setState(() => _stagePaused = !_stagePaused);
                  },
                  onShadow: () => unawaited(_openGuided()),
                  onBoardFallback: () {
                    setState(() {
                      _turns.add(
                        const _ChatTurn(
                          role: 'system',
                          text: '已切文字板书降级 · 可继续在下方文字答疑',
                        ),
                      );
                      _askMode = true;
                    });
                    _scrollToEnd();
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 2, 16, 0),
                child: Row(
                  children: <Widget>[
                    _ModeTab(
                      label: _askMode ? '精讲' : '精讲 ✓',
                      selected: !_askMode,
                      onTap: () {
                        setState(() => _askMode = false);
                        unawaited(_openGuided());
                      },
                    ),
                    const SizedBox(width: 16),
                    _ModeTab(
                      label: '答疑',
                      selected: _askMode,
                      onTap: () => setState(() => _askMode = true),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: <Widget>[
                    for (final TutorFocusMaterial chip in _chips)
                      _OutlineChip(
                        label: chip.label,
                        selected: chip.materialId == _focus.materialId,
                        onTap: () => _selectChip(chip),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: ListView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                  itemCount: _turns.length,
                  itemBuilder: (BuildContext context, int index) {
                    return _Bubble(
                      turn: _turns[index],
                      personaAsset: persona.assetPath,
                    );
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _busy ? null : () => unawaited(_openGuided()),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppDesignTokens.navAccent,
                      foregroundColor: AppDesignTokens.onAccent,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text(
                      '继续精讲 / 跟读',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 2, 8, 0),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => unawaited(
                                _send(
                                  '请用口语风格简要讲解 ${_focus.materialId} 的核心用法，并给我一句可以马上开口说的例句。',
                                ),
                              ),
                      style: TextButton.styleFrom(
                        foregroundColor: AppDesignTokens.textSecondary,
                        visualDensity: VisualDensity.compact,
                      ),
                      child: const Text(
                        '文字追问',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    Text(
                      '·',
                      style: TextStyle(
                        color: AppDesignTokens.textSecondary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => unawaited(_startVoiceChallenge()),
                      style: TextButton.styleFrom(
                        foregroundColor: AppDesignTokens.textSecondary,
                        visualDensity: VisualDensity.compact,
                      ),
                      child: const Text(
                        '开口互动',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 12, 10),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border(
                        top: BorderSide(color: AppDesignTokens.borderGray),
                      ),
                    ),
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: TextField(
                            controller: _input,
                            minLines: 1,
                            maxLines: 4,
                            enabled: !_busy,
                            style: TextStyle(
                              color: AppDesignTokens.textPrimary,
                            ),
                            decoration: InputDecoration(
                              hintText: '继续问这位数字人导师…',
                              hintStyle: TextStyle(
                                color: AppDesignTokens.textSecondary,
                              ),
                              filled: false,
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 2,
                                vertical: 10,
                              ),
                            ),
                            onSubmitted: (_) => unawaited(_send()),
                          ),
                        ),
                        TextButton(
                          onPressed:
                              _busy ? null : () => unawaited(_send()),
                          style: TextButton.styleFrom(
                            foregroundColor: AppDesignTokens.textSecondary,
                            visualDensity: VisualDensity.compact,
                          ),
                          child: const Text(
                            '发送',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DhStage extends StatelessWidget {
  const _DhStage({
    required this.pulse,
    required this.assetPath,
    required this.personaName,
    required this.focus,
    required this.nodeIndex,
    required this.nodeTotal,
    required this.paused,
    required this.onTogglePause,
    required this.onShadow,
    required this.onBoardFallback,
  });

  final Animation<double> pulse;
  final String assetPath;
  final String personaName;
  final TutorFocusMaterial focus;
  final int nodeIndex;
  final int nodeTotal;
  final bool paused;
  final VoidCallback onTogglePause;
  final VoidCallback onShadow;
  final VoidCallback onBoardFallback;

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 16 / 10,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            ColoredBox(color: AppDesignTokens.softGray),
            AnimatedBuilder(
              animation: pulse,
              builder: (BuildContext context, Widget? child) {
                final double scale = 1.0 + (paused ? 0 : pulse.value * 0.012);
                return Transform.scale(scale: scale, child: child);
              },
              child: Image.asset(
                assetPath,
                fit: BoxFit.cover,
                alignment: const Alignment(0, -0.15),
                errorBuilder:
                    (BuildContext context, Object error, StackTrace? st) {
                  return ColoredBox(
                    color: AppDesignTokens.navAccentSoft,
                    child: Icon(
                      Icons.person_rounded,
                      size: 80,
                      color: AppDesignTokens.navAccent,
                    ),
                  );
                },
              ),
            ),
            Positioned(
              left: 12,
              top: 12,
              child: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.38),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: AppDesignTokens.navAccent,
                    width: 1.5,
                  ),
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: AppDesignTokens.navAccent.withValues(alpha: 0.22),
                      blurRadius: 12,
                    ),
                  ],
                ),
                child: Icon(
                  Icons.mic_none_rounded,
                  color: AppDesignTokens.navAccent,
                  size: 20,
                ),
              ),
            ),
            Positioned(
              left: 16,
              right: 16,
              bottom: 52,
              child: Center(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    '精讲节点 $nodeIndex/$nodeTotal · 共用素材 ${focus.materialId}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                color: Colors.black.withValues(alpha: 0.62),
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Row(
                  children: <Widget>[
                    Icon(
                      Icons.volume_up_rounded,
                      size: 18,
                      color: Colors.white.withValues(alpha: 0.9),
                    ),
                    const Spacer(),
                    TextButton.icon(
                      onPressed: onTogglePause,
                      icon: Icon(
                        paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                        size: 16,
                        color: Colors.white,
                      ),
                      label: Text(
                        paused ? '继续' : '暂停',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: onShadow,
                      icon: const Icon(
                        Icons.record_voice_over_rounded,
                        size: 16,
                        color: Colors.white,
                      ),
                      label: const Text(
                        '跟读',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: onBoardFallback,
                      icon: const Icon(
                        Icons.view_agenda_outlined,
                        size: 16,
                        color: Colors.white,
                      ),
                      label: const Text(
                        '板书降级',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Positioned(
              left: 12,
              top: 12,
              child: IgnorePointer(
                child: Opacity(
                  opacity: 0,
                  child: Text(personaName),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ModeTab extends StatelessWidget {
  const _ModeTab({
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
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(4),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: selected
                      ? AppDesignTokens.navAccent
                      : Colors.transparent,
                  width: 2,
                ),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: Text(
                label,
                style: TextStyle(
                  color: selected
                      ? AppDesignTokens.navAccent
                      : AppDesignTokens.textSecondary,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  fontSize: 13,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _OutlineChip extends StatelessWidget {
  const _OutlineChip({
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
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected
                  ? AppDesignTokens.navAccent.withValues(alpha: 0.55)
                  : AppDesignTokens.borderGray,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected
                  ? AppDesignTokens.navAccent
                  : AppDesignTokens.textSecondary,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
              fontSize: 12,
            ),
          ),
        ),
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.turn, required this.personaAsset});

  final _ChatTurn turn;
  final String personaAsset;

  @override
  Widget build(BuildContext context) {
    final bool mine = turn.role == 'user';
    final bool system = turn.role == 'system';
    if (system) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Center(
          child: Text(
            turn.text,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AppDesignTokens.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      );
    }

    final TextStyle bodyStyle = TextStyle(
      color: mine ? AppDesignTokens.textSecondary : AppDesignTokens.textPrimary,
      height: 1.5,
      fontSize: 14,
    );

    if (mine) {
      return Align(
        alignment: Alignment.centerRight,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 10, left: 36),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width * 0.78,
            ),
            child: Text(
              turn.text,
              textAlign: TextAlign.right,
              style: bodyStyle,
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          ClipOval(
            child: Image.asset(
              personaAsset,
              width: 28,
              height: 28,
              fit: BoxFit.cover,
              errorBuilder:
                  (BuildContext context, Object error, StackTrace? st) {
                return CircleAvatar(
                  radius: 14,
                  backgroundColor: AppDesignTokens.navAccentSoft,
                  child: Icon(
                    Icons.person,
                    size: 16,
                    color: AppDesignTokens.navAccent,
                  ),
                );
              },
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(turn.text, style: bodyStyle),
            ),
          ),
        ],
      ),
    );
  }
}
