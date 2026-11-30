import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../authentication/presentation/auth_session.dart';
import '../../learn_loop/data/learn_loop_client.dart';
import '../../navigation/presentation/navigation_destination.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';

/// 六维水平探针（内测）：多轮问答 → ECS user_levels，不展示雷达图。
class LevelProbeScreen extends ConsumerStatefulWidget {
  const LevelProbeScreen({super.key});

  static const String route = '/ai-tutor/level-probe';

  @override
  ConsumerState<LevelProbeScreen> createState() => _LevelProbeScreenState();
}

class _LevelProbeScreenState extends ConsumerState<LevelProbeScreen> {
  final TextEditingController _answer = TextEditingController();
  final ScrollController _scroll = ScrollController();

  String _sessionId = '';
  int _turnIndex = 0;
  int _maxTurns = 6;
  String _question = '';
  String _feedback = '';
  String _dimension = '';
  String _shadowSentence = '';
  bool _done = false;
  bool _busy = false;
  bool _finished = false;
  String _finishCopy = '';

  LearnLoopClient _client() => LearnLoopClient(
        apiBaseUrl: ref.read(learningSettingsProvider).resolvedCloudApiBaseUrl,
        authToken: ref.read(authSessionProvider).accessToken,
      );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_boot()));
  }

  @override
  void dispose() {
    _answer.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _boot() async {
    final String token = ref.read(authSessionProvider).accessToken.trim();
    if (token.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先登录后再使用水平探针')),
      );
      context.pop();
      return;
    }
    setState(() => _busy = true);
    try {
      final Map<String, dynamic> started = await _client().startLevelAssessment();
      _sessionId = '${started['session_id'] ?? ''}'.trim();
      _maxTurns = (started['max_turns'] as num?)?.toInt() ?? 6;
      if (_sessionId.isEmpty) {
        throw StateError('no session');
      }
      await _nextTurn(answer: '');
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('水平探针需要 ECS 连接 DeepTutor，当前暂不可用。'),
        ),
      );
      context.pop();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _nextTurn({required String answer}) async {
    if (_sessionId.isEmpty) return;
    setState(() => _busy = true);
    try {
      final Map<String, dynamic> turn = await _client().levelAssessmentTurn(
        sessionId: _sessionId,
        answer: answer,
      );
      if (!mounted) return;
      setState(() {
        _turnIndex = (turn['turn_index'] as num?)?.toInt() ?? _turnIndex + 1;
        _maxTurns = (turn['max_turns'] as num?)?.toInt() ?? _maxTurns;
        _question = '${turn['question'] ?? ''}'.trim();
        _feedback = '${turn['feedback'] ?? ''}'.trim();
        _dimension = '${turn['dimension'] ?? ''}'.trim();
        _shadowSentence = '${turn['speaking_shadow_sentence'] ?? ''}'.trim();
        _done = turn['done'] == true;
        if (answer.isEmpty) {
          _answer.clear();
        }
      });
      if (_done && answer.isNotEmpty) {
        await _finish();
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('出题失败，请稍后重试')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
      _scrollToEnd();
    }
  }

  Future<void> _submitAnswer() async {
    final String text = _answer.text.trim();
    if (text.isEmpty || _busy) return;
    _answer.clear();
    await _nextTurn(answer: text);
  }

  Future<void> _finish() async {
    if (_sessionId.isEmpty || _finished) return;
    setState(() => _busy = true);
    try {
      final Map<String, dynamic> res = await _client().finishLevelAssessment(
        sessionId: _sessionId,
      );
      final List<dynamic> ingested = res['ingested'] as List<dynamic>? ?? <dynamic>[];
      if (!mounted) return;
      final String hint = '${res['profile_hint'] ?? ''}'.trim();
      if (!mounted) return;
      final String msg = hint.isNotEmpty
          ? hint
          : '已更新选材画像（${ingested.length} 条内分），不展示雷达图。';
      context.pop();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
      return;
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('提交探针结果失败')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      unawaited(
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return PadScaffold(
      selectedDestination: NavigationDestination.aiTutor,
      backgroundColor: AppDesignTokens.softWhite,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Row(
                children: <Widget>[
                  IconButton(
                    onPressed: () => context.pop(),
                    icon: Icon(Icons.arrow_back_rounded, color: AppDesignTokens.textPrimary),
                  ),
                  Expanded(
                    child: Text(
                      '六维水平探针（内测）',
                      style: TextStyle(
                        color: AppDesignTokens.textPrimary,
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Text(
                    _finished ? '已完成' : '第 $_turnIndex / $_maxTurns 题',
                    style: TextStyle(
                      color: AppDesignTokens.textSecondary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                controller: _scroll,
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                children: <Widget>[
                  if (_finished)
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppDesignTokens.appWhite,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppDesignTokens.borderGray),
                      ),
                      child: Text(
                        _finishCopy,
                        style: TextStyle(
                          color: AppDesignTokens.textPrimary,
                          height: 1.4,
                        ),
                      ),
                    ),
                  if (_feedback.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 12),
                    Text(
                      _feedback,
                      style: TextStyle(
                        color: AppDesignTokens.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppDesignTokens.appWhite,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppDesignTokens.borderGray),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        if (_dimension.isNotEmpty)
                          Text(
                            '维度 · $_dimension',
                            style: TextStyle(
                              color: AppDesignTokens.navAccent,
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                            ),
                          ),
                        const SizedBox(height: 8),
                        Text(
                          _question.isEmpty ? '正在生成题目…' : _question,
                          style: TextStyle(
                            color: AppDesignTokens.textPrimary,
                            fontSize: 16,
                            height: 1.45,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (_shadowSentence.isNotEmpty) ...<Widget>[
                          const SizedBox(height: 12),
                          Text(
                            '建议跟读（可选 SOE）：$_shadowSentence',
                            style: TextStyle(
                              color: AppDesignTokens.textSecondary,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (!_finished)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: Column(
                  children: <Widget>[
                    TextField(
                      controller: _answer,
                      minLines: 2,
                      maxLines: 5,
                      style: TextStyle(color: AppDesignTokens.textPrimary),
                      decoration: InputDecoration(
                        hintText: '输入你的回答…',
                        hintStyle: TextStyle(color: AppDesignTokens.textSecondary),
                        filled: true,
                        fillColor: AppDesignTokens.appWhite,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: AppDesignTokens.borderGray),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: FilledButton(
                            onPressed: _busy ? null : _submitAnswer,
                            style: FilledButton.styleFrom(
                              backgroundColor: AppDesignTokens.navAccent,
                              foregroundColor: AppDesignTokens.onAccent,
                              padding: const EdgeInsets.symmetric(vertical: 14),
                            ),
                            child: Text(_busy ? '处理中…' : '提交回答'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        OutlinedButton(
                          onPressed: _busy || !_done ? null : () => unawaited(_finish()),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppDesignTokens.textPrimary,
                            side: BorderSide(color: AppDesignTokens.borderGray),
                            padding: const EdgeInsets.symmetric(
                              vertical: 14,
                              horizontal: 16,
                            ),
                          ),
                          child: const Text('结束探针'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}