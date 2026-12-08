import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../authentication/presentation/auth_session.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../data/reading_companion_client.dart';
import '../data/reading_tts.dart';

/// 受控伴读对话页（最小通路）：提问 → 口述作答 → 双维反馈 → 规范句跟读收口。
///
/// 说明：本版作答走文本输入；语音转写（ASR）与跟读相似度打分复用既有链路，
/// 排在 P1 接入。跟读按钮当前以占位达标分提交，服务侧只判定达标与计数。
class ReadingCompanionScreen extends ConsumerStatefulWidget {
  const ReadingCompanionScreen({
    super.key,
    required this.materialId,
    this.materialType = 'reading',
    this.chunkText = '',
    this.referencePoints = const <String>[],
    this.level = '',
    this.questionLevel = 'L1',
  });

  final String materialId;
  final String materialType;
  final String chunkText;
  final List<String> referencePoints;
  final String level;
  final String questionLevel;

  @override
  ConsumerState<ReadingCompanionScreen> createState() =>
      _ReadingCompanionScreenState();
}

class _ChatMsg {
  const _ChatMsg({
    required this.role,
    required this.text,
    this.kind = 'feedback',
  });

  /// `ai` | `child`
  final String role;

  final String text;

  /// question / praise / model / hint / note / feedback
  final String kind;
}

class _ReadingCompanionScreenState
    extends ConsumerState<ReadingCompanionScreen> {
  final List<_ChatMsg> _messages = <_ChatMsg>[];
  final TextEditingController _answerController = TextEditingController();

  ReadingCompanionClient get _client => ReadingCompanionClient(
        apiBaseUrl: ref.read(learningSettingsProvider).resolvedCloudApiBaseUrl,
        authToken: ref.read(authSessionProvider).accessToken,
      );

  bool _busy = true;
  String? _sessionId;
  String? _currentQuestion;
  String? _currentTurnId;
  String? _modelSentence;
  bool _awaitingReadback = false;
  bool _awaitingRetry = false;
  String _blockState = 'pending';
  String? _error;

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  @override
  void dispose() {
    _answerController.dispose();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final Map<String, dynamic> session = await _client.startSession(
        materialId: widget.materialId,
        materialType: widget.materialType,
      );
      if (!mounted) return;
      setState(() {
        _sessionId = session['session_id'] as String?;
        _blockState = session['block_state'] as String? ?? 'pending';
      });
      await _nextQuestion();
    } catch (exc) {
      if (!mounted) return;
      setState(() {
        _error = '伴读会话开启失败：$exc';
        _busy = false;
      });
    }
  }

  Future<void> _nextQuestion() async {
    final String? sessionId = _sessionId;
    if (sessionId == null) return;
    setState(() => _busy = true);
    try {
      final Map<String, dynamic> result = await _client.prepareQuestion(
        sessionId: sessionId,
        chunkText: widget.chunkText,
        referencePoints: widget.referencePoints,
        level: widget.level,
        questionLevel: widget.questionLevel,
      );
      if (!mounted) return;
      if (result['ok'] == true && (result['question'] as String? ?? '').isNotEmpty) {
        final String question = result['question'] as String;
        setState(() {
          _currentQuestion = question;
          _currentTurnId = null;
          _modelSentence = null;
          _awaitingReadback = false;
          _awaitingRetry = false;
          _messages.add(_ChatMsg(role: 'ai', text: question, kind: 'question'));
        });
        await speakReadingText(ref, question);
      } else {
        setState(() {
          _messages.add(
            const _ChatMsg(
              role: 'ai',
              text: '这一块的题目暂时生成不出来，可以先读完再继续。',
              kind: 'note',
            ),
          );
        });
      }
    } catch (exc) {
      if (!mounted) return;
      setState(() => _error = '出题失败：$exc');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submitAnswer() async {
    final String? sessionId = _sessionId;
    final String? question = _currentQuestion;
    final String spoken = _answerController.text.trim();
    if (sessionId == null || question == null || spoken.isEmpty || _busy) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _messages.add(_ChatMsg(role: 'child', text: spoken));
      _answerController.clear();
    });
    try {
      final Map<String, dynamic> result = await _client.submitTurn(
        sessionId: sessionId,
        promptText: question,
        spokenText: spoken,
        chunkText: widget.chunkText,
        referencePoints: widget.referencePoints,
        level: widget.level,
      );
      if (!mounted) return;

      final String outcome = (result['outcome'] as String? ?? '').trim();
      final String? turnId =
          (result['turn'] as Map<String, dynamic>?)?['turn_id'] as String?;
      final String praise = (result['praise'] as String? ?? '').trim();
      final String modelSentence =
          (result['model_sentence'] as String? ?? '').trim();
      final List<String> focusWords =
          (result['focus_words'] as List<dynamic>? ?? const <dynamic>[])
              .map((Object? e) => e?.toString() ?? '')
              .where((String e) => e.isNotEmpty)
              .toList();
      _blockState = result['block_state'] as String? ?? _blockState;

      if (result['ok'] != true) {
        setState(() {
          _messages.add(
            const _ChatMsg(
              role: 'ai',
              text: '这一轮先放一放，稍后可以再试。',
              kind: 'note',
            ),
          );
        });
        return;
      }

      setState(() {
        _currentTurnId = turnId;
        if (praise.isNotEmpty) {
          _messages.add(_ChatMsg(role: 'ai', text: praise, kind: 'praise'));
        }
      });

      if (outcome == 'model_readback' && modelSentence.isNotEmpty) {
        setState(() {
          _modelSentence = modelSentence;
          _awaitingReadback = true;
          _awaitingRetry = false;
          _messages.add(
            _ChatMsg(role: 'ai', text: modelSentence, kind: 'model'),
          );
        });
        await speakReadingText(ref, modelSentence);
      } else if (outcome == 'hint_retry') {
        setState(() {
          _awaitingRetry = true;
          _awaitingReadback = false;
          final String hint = focusWords.isNotEmpty
              ? '可以用上这些词再试一次：${focusWords.join('、')}'
              : '换个说法再试一次。';
          _messages.add(_ChatMsg(role: 'ai', text: hint, kind: 'hint'));
        });
      } else {
        // praise：要点与表达都达标，直接进入下一题。
        setState(() {
          _awaitingRetry = false;
          _awaitingReadback = false;
        });
      }
    } catch (exc) {
      if (!mounted) return;
      setState(() => _error = '作答提交失败：$exc');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submitReadback() async {
    final String? turnId = _currentTurnId;
    if (turnId == null || _busy) return;
    setState(() => _busy = true);
    try {
      // TODO(P1): 接入既有 ASR 相似度打分，替换占位达标分。
      final Map<String, dynamic> result =
          await _client.submitReadback(turnId: turnId, score: 90);
      if (!mounted) return;
      final bool passed = result['passed'] == true;
      setState(() {
        _awaitingReadback = false;
        _messages.add(
          _ChatMsg(
            role: 'ai',
            text: passed ? '跟读达标，说得不错。' : '再跟读一遍这句。',
            kind: 'note',
          ),
        );
      });
    } catch (exc) {
      if (!mounted) return;
      setState(() => _error = '跟读提交失败：$exc');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _finishBlock() async {
    final String? sessionId = _sessionId;
    if (sessionId == null || _busy) return;
    setState(() => _busy = true);
    try {
      final Map<String, dynamic> result =
          await _client.finishBlock(sessionId: sessionId);
      if (!mounted) return;
      setState(() {
        _blockState = result['block_state'] as String? ?? _blockState;
        _messages.add(
          _ChatMsg(
            role: 'ai',
            text: '本块收口：${_blockStateLabel(_blockState)}。',
            kind: 'note',
          ),
        );
      });
    } catch (exc) {
      if (!mounted) return;
      setState(() => _error = '块收口失败：$exc');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _blockStateLabel(String state) => switch (state) {
        'passed' => '已通过',
        'reteach' => '需要巩固',
        'skipped' => '已跳过',
        'active' => '问答中',
        _ => '待开始',
      };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('伴读练习'),
        actions: <Widget>[
          IconButton(
            tooltip: '完成本块',
            onPressed: _busy ? null : _finishBlock,
            icon: const Icon(Icons.check_circle_outline),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          if (_error != null)
            Container(
              width: double.infinity,
              color: AppDesignTokens.dangerSoft,
              padding: const EdgeInsets.all(12),
              child: Text(
                _error!,
                style: TextStyle(color: AppDesignTokens.textPrimary),
              ),
            ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: _messages.length,
              itemBuilder: (BuildContext context, int index) =>
                  _buildBubble(_messages[index]),
            ),
          ),
          if (_awaitingReadback && _modelSentence != null)
            _buildReadbackCard(),
          _buildInputBar(),
        ],
      ),
    );
  }

  Widget _buildBubble(_ChatMsg msg) {
    final bool isAi = msg.role == 'ai';
    final Color surface = isAi
        ? AppDesignTokens.appWhite
        : AppDesignTokens.skyLight;
    final Alignment align =
        isAi ? Alignment.centerLeft : Alignment.centerRight;
    final EdgeInsets margin = EdgeInsets.only(
      bottom: 12,
      left: isAi ? 0 : 48,
      right: isAi ? 48 : 0,
    );

    return Align(
      alignment: align,
      child: Container(
        margin: margin,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppDesignTokens.borderGray),
        ),
        child: Text(
          msg.text,
          style: TextStyle(
            color: AppDesignTokens.textPrimary,
            fontSize: 15,
          ),
        ),
      ),
    );
  }

  Widget _buildReadbackCard() {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppDesignTokens.selectedSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppDesignTokens.borderGray),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            '跟着说一遍：',
            style: TextStyle(
              color: AppDesignTokens.textSecondary,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            _modelSentence ?? '',
            style: TextStyle(
              color: AppDesignTokens.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              TextButton.icon(
                onPressed: _busy
                    ? null
                    : () => speakReadingText(ref, _modelSentence ?? ''),
                icon: const Icon(Icons.volume_up),
                label: const Text('播放'),
              ),
              const Spacer(),
              ElevatedButton(
                onPressed: _busy ? null : _submitReadback,
                child: const Text('跟读完成'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildInputBar() {
    final bool canSend = !_busy &&
        _currentQuestion != null &&
        !_awaitingReadback;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        8,
        16,
        MediaQuery.of(context).padding.bottom + 12,
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: TextField(
              controller: _answerController,
              enabled: !_busy && !_awaitingReadback,
              decoration: InputDecoration(
                hintText: _awaitingRetry ? '用自己的话再说一遍' : '用英文回答',
                border: const OutlineInputBorder(),
                isDense: true,
              ),
              onSubmitted: (_) => _submitAnswer(),
            ),
          ),
          const SizedBox(width: 10),
          IconButton(
            onPressed: canSend ? _submitAnswer : null,
            icon: const Icon(Icons.send),
            tooltip: '发送作答',
          ),
        ],
      ),
    );
  }
}
