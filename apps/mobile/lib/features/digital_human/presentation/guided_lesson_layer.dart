import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../constants/feature_flags.dart';
import '../../authentication/presentation/account_storage.dart';
import '../../authentication/presentation/auth_session.dart';
import '../../daily_path/data/today_journey_store.dart';
import '../../learn_loop/data/learn_loop_client.dart';
import '../../player/domain/pronunciation_assessment.dart';
import '../../player/presentation/widgets/pronunciation_assessment_dialog.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../shared/data/word_pronunciation_service.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../data/guided_lesson_client.dart';
import '../domain/guided_lesson.dart';

/// Full-screen invoke layer for material-anchored digital-human lessons (PRD).
///
/// Product default is press-and-hold / simplex; full-duplex is gated by
/// [digitalHumanFullDuplexEnabled].
Future<void> showGuidedLessonLayer(
  BuildContext context, {
  required String materialType,
  required String materialId,
  String mode = 'simplex',
  String? scriptId,
}) {
  final String resolvedMode =
      digitalHumanFullDuplexEnabled && mode == 'duplex' ? 'duplex' : 'simplex';
  return showGeneralDialog<void>(
    context: context,
    barrierColor: Colors.black54,
    pageBuilder: (
      BuildContext ctx,
      Animation<double> a1,
      Animation<double> a2,
    ) {
      return GuidedLessonLayer(
        materialType: materialType,
        materialId: materialId,
        mode: resolvedMode,
        scriptId: scriptId,
      );
    },
  );
}

class GuidedLessonLayer extends ConsumerStatefulWidget {
  const GuidedLessonLayer({
    required this.materialType,
    required this.materialId,
    this.mode = 'simplex',
    this.scriptId,
    super.key,
  });

  final String materialType;
  final String materialId;
  final String mode;
  final String? scriptId;

  @override
  ConsumerState<GuidedLessonLayer> createState() => _GuidedLessonLayerState();
}

class _GuidedLessonLayerState extends ConsumerState<GuidedLessonLayer> {
  DhGuideState _state = DhGuideState.loading;
  String? _error;
  DhScript? _script;
  DhSession? _session;
  int _index = 0;
  String? _lastScoreLabel;
  final TextEditingController _duplexInput = TextEditingController();
  String _pullbackHint = '';
  bool _degraded = false;
  String _playbackMode = '';
  bool _speaking = false;
  Map<String, dynamic>? _todayAfter;

  @override
  void initState() {
    super.initState();
    unawaited(_boot());
  }

  @override
  void dispose() {
    _duplexInput.dispose();
    super.dispose();
  }

  GuidedLessonClient _client() {
    return GuidedLessonClient(
      apiBaseUrl: ref.read(learningSettingsProvider).resolvedCloudApiBaseUrl,
      authToken: ref.read(authSessionProvider).accessToken,
    );
  }

  Future<void> _boot() async {
    setState(() {
      _state = DhGuideState.loading;
      _error = null;
    });
    try {
      final GuidedLessonStartResult result = await _client().startSession(
        materialType: widget.materialType,
        materialId: widget.materialId,
        mode: widget.mode,
        scriptId: widget.scriptId,
      );
      if (!mounted) return;
      setState(() {
        _script = result.script;
        _session = result.session;
        _index = 0;
        _degraded = result.degraded;
        _playbackMode = result.playbackMode;
        _state = result.degraded ? DhGuideState.degraded : DhGuideState.explaining;
      });
    } on GuidedLessonQuotaException catch (e) {
      if (!mounted) return;
      setState(() {
        _state = DhGuideState.pendingAnchor;
        _error = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _state = DhGuideState.pendingAnchor;
        _error = '该素材暂无讲解脚本，或需要先登录。';
      });
    }
  }

  DhSegment? get _current {
    final DhScript? script = _script;
    if (script == null || script.segments.isEmpty) return null;
    if (_index < 0 || _index >= script.segments.length) return null;
    return script.segments[_index];
  }

  Future<void> _advance({double? score, bool? passed}) async {
    final DhSegment? seg = _current;
    final DhSession? session = _session;
    if (seg == null || session == null) return;
    try {
      final DhSession updated = await _client().completeNode(
        sessionId: session.sessionId,
        nodeId: seg.nodeId,
        score: score,
        isPassed: passed,
      );
      if (!mounted) return;
      final int next = _index + 1;
      if (next >= (_script?.segments.length ?? 0)) {
        setState(() {
          _session = updated;
          _state = DhGuideState.finished;
          _lastScoreLabel = score == null ? null : '本句 ${score.round()} 分';
        });
        unawaited(
          TodayJourneyStore(
            ref.read(studyAccountProvider),
            DateTime.now(),
          ).markOralTrackDone(),
        );
        unawaited(_loadTodayAfterFinish());
        return;
      }
      setState(() {
        _session = updated;
        _index = next;
        _state = DhGuideState.explaining;
        _lastScoreLabel = score == null ? null : '本句 ${score.round()} 分';
        _pullbackHint = '';
      });
    } catch (_) {
      // Offline / error: still advance locally so the outline can finish.
      final int next = _index + 1;
      if (!mounted) return;
      if (next >= (_script?.segments.length ?? 0)) {
        setState(() => _state = DhGuideState.finished);
        unawaited(_loadTodayAfterFinish());
      } else {
        setState(() {
          _index = next;
          _state = DhGuideState.explaining;
        });
      }
    }
  }

  Future<void> _loadTodayAfterFinish() async {
    try {
      final Map<String, dynamic> today = await LearnLoopClient(
        apiBaseUrl: ref.read(learningSettingsProvider).resolvedCloudApiBaseUrl,
        authToken: ref.read(authSessionProvider).accessToken,
      ).today();
      if (!mounted) return;
      setState(() => _todayAfter = today);
    } catch (_) {}
  }

  Future<void> _speakDemo() async {
    final DhSegment? seg = _current;
    final String text = (seg?.demoText.isNotEmpty ?? false)
        ? seg!.demoText
        : (seg?.narration ?? '');
    if (text.trim().isEmpty || _speaking) return;
    setState(() => _speaking = true);
    try {
      await ref.read(wordPronunciationServiceProvider).speak(text);
    } catch (_) {
      // Local TTS may be unavailable; text board remains usable.
    } finally {
      if (mounted) setState(() => _speaking = false);
    }
  }

  Future<void> _onPractice() async {
    final DhSegment? seg = _current;
    if (seg == null) return;
    final DhQuestion? q = seg.question;
    final String target =
        (q?.reference.isNotEmpty ?? false) ? q!.reference : seg.demoText;
    if (target.isEmpty) {
      await _advance(passed: true);
      return;
    }
    setState(() => _state = DhGuideState.asking);
    await showPronunciationAssessmentDialog(
      context,
      target: PronunciationAssessmentTarget.wordOnly(target),
      episodeId: 'dh:${_script?.scriptId ?? ''}:${seg.nodeId}',
      onResult: (PronunciationAssessmentResult result) {
        final double score = result.suggestedScore ?? result.accuracy ?? 0;
        final bool passed = score >= (q?.passScore ?? 80);
        setState(() => _state = DhGuideState.feedback);
        unawaited(_advance(score: score, passed: passed));
      },
    );
    if (mounted && _state == DhGuideState.asking) {
      setState(() => _state = DhGuideState.explaining);
    }
  }

  Future<void> _onDuplexSubmit() async {
    final String text = _duplexInput.text.trim();
    if (text.isEmpty) return;
    final Map<String, String> classified = await _client().classifyDuplex(
      text: text,
      materialTitle: _script?.title ?? widget.materialId,
    );
    if (!mounted) return;
    _duplexInput.clear();
    final String action = classified['action'] ?? '';
    if (action == 'pullback') {
      setState(() {
        _pullbackHint = classified['reply']?.isNotEmpty ?? false
            ? classified['reply']!
            : '我们先继续当前素材。';
      });
      return;
    }
    if (action == 'handoff_tutor') {
      Navigator.of(context).pop();
      unawaited(
        context.push(
          '/ai-tutor?material=${Uri.encodeComponent(widget.materialId)}'
          '&type=${Uri.encodeComponent(widget.materialType)}',
        ),
      );
      return;
    }
    if (action == 'repeat') {
      setState(() => _pullbackHint = '好，继续听当前示范句。');
      return;
    }
    setState(() => _pullbackHint = '已记下你的问题，讲解结束后可去 AI 导师深挖。');
  }

  void _openTutor() {
    final String materialId =
        _current?.nextAction?.materialId.isNotEmpty ?? false
            ? _current!.nextAction!.materialId
            : widget.materialId;
    Navigator.of(context).pop();
    unawaited(
      context.push(
        '/ai-tutor?material=${Uri.encodeComponent(materialId)}'
        '&type=${Uri.encodeComponent(widget.materialType)}',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppDesignTokens.softWhite,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 12, 0),
              child: Row(
                children: <Widget>[
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(
                      Icons.close_rounded,
                      color: AppDesignTokens.textPrimary,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      _script?.title ?? '数字人精讲',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: AppDesignTokens.textPrimary,
                      ),
                    ),
                  ),
                  if (_script != null)
                    Text(
                      '${_index + 1}/${_script!.segments.length}',
                      style: TextStyle(
                        color: AppDesignTokens.textSecondary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                ],
              ),
            ),
            if (_script != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: (_index + 1) / _script!.segments.length,
                    minHeight: 6,
                    backgroundColor: AppDesignTokens.softGray,
                    color: AppDesignTokens.brandGreen,
                  ),
                ),
              ),
            Expanded(child: _buildBody()),
          ],
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_state == DhGuideState.loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_state == DhGuideState.pendingAnchor) {
      final bool quota = (_error ?? '').contains('次数') ||
          (_error ?? '').contains('暂未开通');
      return _MessagePane(
        title: quota ? '今日次数已用完' : '暂无讲解脚本',
        body: _error ?? '请先在内容页选择已配置的素材。',
        actionLabel: '返回',
        onAction: () => Navigator.of(context).pop(),
      );
    }
    if (_state == DhGuideState.finished) {
      final Map<String, dynamic>? today = _todayAfter;
      final String todayLine = today == null
          ? '跟读成绩已回写。可以返回内容页，或去 AI 导师继续深挖。'
          : '今日记录：精讲节点 ${today['dh_nodes'] ?? 0}，'
              ' 完成会话 ${today['dh_sessions'] ?? 0}。'
              '${today['guided_done'] == true ? ' 口语轨道已勾选。' : ''}';
      return _MessagePane(
        title: '本次讲解完成',
        body: todayLine,
        actionLabel: '去 AI 导师深挖本篇',
        onAction: _openTutor,
        secondaryLabel: '关闭',
        onSecondary: () => Navigator.of(context).pop(),
      );
    }
    final DhSegment? seg = _current;
    if (seg == null) {
      return _MessagePane(
        title: '讲解异常',
        body: '无法加载当前节点。',
        actionLabel: '关闭',
        onAction: () => Navigator.of(context).pop(),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
      children: <Widget>[
        if (_degraded || _state == DhGuideState.degraded) ...<Widget>[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            margin: const EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(
              color: AppDesignTokens.appWhite,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppDesignTokens.borderGray),
            ),
            child: Text(
              '当前为文字板书讲解（预生成视频未命中）。模式：${_playbackMode.isEmpty ? 'degraded' : _playbackMode}',
              style: TextStyle(
                color: AppDesignTokens.textSecondary,
                fontSize: 13,
                height: 1.35,
              ),
            ),
          ),
        ],
        Text(
          seg.title,
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w900,
            color: AppDesignTokens.textPrimary,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          seg.narration,
          style: TextStyle(
            fontSize: 16,
            height: 1.5,
            color: AppDesignTokens.textPrimary,
          ),
        ),
        if (seg.board.isNotEmpty) ...<Widget>[
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppDesignTokens.appWhite,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppDesignTokens.borderGray),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                for (final String line in seg.board)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      '· $line',
                      style: TextStyle(
                        color: AppDesignTokens.textSecondary,
                        height: 1.35,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
        if (seg.demoText.isNotEmpty) ...<Widget>[
          const SizedBox(height: 16),
          Text(
            seg.demoText,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: AppDesignTokens.primaryBlue,
              height: 1.4,
            ),
          ),
        ],
        if (_lastScoreLabel != null) ...<Widget>[
          const SizedBox(height: 8),
          Text(
            _lastScoreLabel!,
            style: const TextStyle(
              color: AppDesignTokens.brandGreenDark,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
        if (_pullbackHint.isNotEmpty) ...<Widget>[
          const SizedBox(height: 8),
          Text(
            _pullbackHint,
            style: const TextStyle(color: AppDesignTokens.orange),
          ),
        ],
        const SizedBox(height: 16),
        OutlinedButton.icon(
          onPressed: _speaking ? null : () => unawaited(_speakDemo()),
          style: OutlinedButton.styleFrom(
            foregroundColor: AppDesignTokens.textPrimary,
            side: BorderSide(color: AppDesignTokens.borderGray),
            padding: const EdgeInsets.symmetric(vertical: 12),
          ),
          icon: Icon(
            _speaking ? Icons.volume_up_rounded : Icons.volume_up_outlined,
          ),
          label: Text(_speaking ? '播放中…' : '听示范'),
        ),
        const SizedBox(height: 10),
        if (seg.needsResponse)
          FilledButton(
            onPressed: _onPractice,
            style: FilledButton.styleFrom(
              backgroundColor: AppDesignTokens.brandGreen,
              foregroundColor: AppDesignTokens.onAccent,
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            child: Text(seg.kind == 'shadow' ? '开始跟读' : '作答'),
          )
        else
          FilledButton(
            onPressed: () => unawaited(_advance()),
            style: FilledButton.styleFrom(
              backgroundColor: AppDesignTokens.brandGreen,
              foregroundColor: AppDesignTokens.onAccent,
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            child: const Text('下一段'),
          ),
        if (widget.mode == 'duplex') ...<Widget>[
          const SizedBox(height: 16),
          TextField(
            controller: _duplexInput,
            decoration: InputDecoration(
              labelText: '课中提问（受限双工）',
              hintText: '只问与当前素材相关的问题',
              filled: true,
              fillColor: AppDesignTokens.appWhite,
            ),
            onSubmitted: (_) => unawaited(_onDuplexSubmit()),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: () => unawaited(_onDuplexSubmit()),
            child: const Text('发送提问'),
          ),
        ],
      ],
    );
  }
}

class _MessagePane extends StatelessWidget {
  const _MessagePane({
    required this.title,
    required this.body,
    required this.actionLabel,
    required this.onAction,
    this.secondaryLabel,
    this.onSecondary,
  });

  final String title;
  final String body;
  final String actionLabel;
  final VoidCallback onAction;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w900,
              color: AppDesignTokens.textPrimary,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            body,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 15,
              height: 1.45,
              color: AppDesignTokens.textSecondary,
            ),
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: onAction,
            style: FilledButton.styleFrom(
              backgroundColor: AppDesignTokens.brandGreen,
              foregroundColor: AppDesignTokens.onAccent,
            ),
            child: Text(actionLabel),
          ),
          if (secondaryLabel != null && onSecondary != null) ...<Widget>[
            const SizedBox(height: 10),
            TextButton(onPressed: onSecondary, child: Text(secondaryLabel!)),
          ],
        ],
      ),
    );
  }
}
