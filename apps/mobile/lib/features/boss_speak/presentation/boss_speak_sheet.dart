import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../../authentication/presentation/auth_session.dart';
import '../../reading/data/reading_companion_client.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../data/boss_speak_providers.dart';
import '../data/boss_speak_store.dart';
import '../domain/boss_speak_loop.dart';

/// Boss 中译英挑战面板：提示 → 强制作答 → 默认亮答案 → 回填。
///
/// 塔防 Boss 血量见底时弹出，[onFinished] 回传本轮结果（扣点、是否收藏）。
class BossSpeakSheet extends ConsumerStatefulWidget {
  const BossSpeakSheet({
    required this.turn,
    this.rules = const BossSpeakRules(),
    this.onFinished,
    super.key,
  });

  final BossSpeakTurn turn;
  final BossSpeakRules rules;
  final ValueChanged<BossSpeakState>? onFinished;

  static Future<BossSpeakState?> show(
    BuildContext context, {
    required BossSpeakTurn turn,
    BossSpeakRules rules = const BossSpeakRules(),
  }) {
    return showModalBottomSheet<BossSpeakState>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: AppDesignTokens.appWhite,
      builder: (BuildContext context) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: BossSpeakSheet(turn: turn, rules: rules),
      ),
    );
  }

  @override
  ConsumerState<BossSpeakSheet> createState() => _BossSpeakSheetState();
}

class _BossSpeakSheetState extends ConsumerState<BossSpeakSheet> {
  late BossSpeakLoop _loop;
  final TextEditingController _input = TextEditingController();
  final AudioRecorder _recorder = AudioRecorder();
  bool _busy = false;
  bool _recording = false;
  String? _recordingPath;

  @override
  void initState() {
    super.initState();
    _loop = BossSpeakLoop(turn: widget.turn, rules: widget.rules);
  }

  ReadingCompanionClient get _client => ReadingCompanionClient(
        apiBaseUrl: ref.read(learningSettingsProvider).resolvedCloudApiBaseUrl,
        authToken: ref.read(authSessionProvider).accessToken,
      );

  @override
  void dispose() {
    _input.dispose();
    unawaited(_recorder.dispose());
    super.dispose();
  }

  /// 点按录音：再点一次结束，转写后直接提交判分。
  Future<void> _toggleRecording() async {
    if (_busy) return;
    if (_recording) {
      await _stopRecording();
      return;
    }
    final bool allowed = await _recorder.hasPermission();
    if (!allowed) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('需要麦克风权限才能语音作答')),
      );
      return;
    }
    final Directory dir = await getTemporaryDirectory();
    final String path =
        '${dir.path}/boss-speak-${DateTime.now().millisecondsSinceEpoch}.m4a';
    await _recorder.start(const RecordConfig(), path: path);
    if (!mounted) return;
    setState(() {
      _recording = true;
      _recordingPath = path;
    });
  }

  Future<void> _stopRecording() async {
    final String? recorded = await _recorder.stop();
    final String filePath = (recorded ?? _recordingPath ?? '').trim();
    if (mounted) {
      setState(() {
        _recording = false;
        _recordingPath = null;
      });
    }
    if (filePath.isEmpty || !File(filePath).existsSync()) return;
    try {
      final List<int> bytes = await File(filePath).readAsBytes();
      if (bytes.length < 256) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('录音太短，多说一会儿再提交')),
        );
        return;
      }
      if (!mounted) return;
      setState(() => _busy = true);
      final Map<String, dynamic> asr = await _client.transcribe(bytes: bytes);
      final String text = '${asr['text'] ?? ''}'.trim();
      if (!mounted) return;
      setState(() => _busy = false);
      if (text.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('没听清，靠近麦克风再说一次')),
        );
        return;
      }
      _input.text = text;
      await _submit();
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('语音识别暂不可用，可改用打字')),
      );
    } finally {
      try {
        await File(filePath).delete();
      } catch (_) {}
    }
  }

  BossSpeakState get _s => _loop.state;

  Future<void> _submit() async {
    if (_busy) return;
    final String answer = _input.text.trim();
    if (answer.isEmpty) return;
    setState(() => _busy = true);
    final BossGrade grade =
        await ref.read(bossSpeakJudgeProvider).grade(widget.turn, answer);
    if (!mounted) return;
    setState(() {
      _loop = _loop..submit(grade);
      _input.clear();
      _busy = false;
    });
    await _syncBackfill(answer, grade);
  }

  /// 亮答案后自动回填一次：规范句进句库，错误表达进错句本。
  Future<void> _syncBackfill(String spoken, BossGrade grade) async {
    final BossSpeakStore? store = await ref.read(bossSpeakStoreProvider.future);
    if (store == null) return;
    final BossSpeakState s = _s;
    if (s.phase != BossPhase.revealed) return;
    final String? sentence = s.sentenceToSave;
    if (sentence != null) {
      await store.saveSentence(
        sentence: sentence,
        targetWord: widget.turn.targetWord,
        turnId: widget.turn.turnId,
      );
      if (mounted) setState(() => _loop = _loop..saveSentence());
    }
    if (s.shouldRecordError) {
      await store.saveError(
        spoken: spoken,
        model: widget.turn.modelSentence,
        errorTags: grade.errorTags,
        targetWord: widget.turn.targetWord,
        turnId: widget.turn.turnId,
        penalty: s.penalty,
      );
      if (mounted) setState(() => _loop = _loop..recordError());
    }
  }

  void _close() {
    final BossSpeakState s = _loop.state;
    final BossSpeakState done = s.phase == BossPhase.revealed ? (_loop..finish()).state : s;
    widget.onFinished?.call(done);
    Navigator.of(context).pop(done);
  }

  void _skip() {
    setState(() => _loop = _loop..skip());
    _close();
  }

  @override
  Widget build(BuildContext context) {
    final BossSpeakState s = _s;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    'Boss 挑战 · 中译英',
                    style: TextStyle(
                      color: AppDesignTokens.textPrimary,
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                _AttemptPills(current: s.attempt, total: s.rules.maxAttempts),
              ],
            ),
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppDesignTokens.softGray,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                widget.turn.promptZh,
                style: TextStyle(
                  color: AppDesignTokens.textPrimary,
                  fontSize: 16,
                  height: 1.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: 10),
            if (s.hintUsed) ...<Widget>[
              _HintCard(turn: widget.turn),
              const SizedBox(height: 10),
            ],
            if (s.phase == BossPhase.answering) ...<Widget>[
              TextField(
                controller: _input,
                enabled: !_busy,
                minLines: 1,
                maxLines: 3,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _submit(),
                style: TextStyle(color: AppDesignTokens.textPrimary),
                decoration: InputDecoration(
                  hintText: '说出或写下英文',
                  hintStyle: TextStyle(color: AppDesignTokens.textSecondary),
                  filled: true,
                  fillColor: AppDesignTokens.softWhite,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: AppDesignTokens.borderGray),
                  ),
                ),
              ),
              if (s.isForced)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    '这一遍要自己说完，不能跳过。',
                    style: TextStyle(color: AppDesignTokens.textSecondary, fontSize: 12),
                  ),
                ),
              const SizedBox(height: 12),
              Row(
                children: <Widget>[
                  if (s.canHint)
                    OutlinedButton.icon(
                      onPressed: () => setState(() => _loop = _loop..requestHint()),
                      icon: const Icon(Icons.lightbulb_outline, size: 18),
                      label: const Text('提示'),
                    ),
                  const SizedBox(width: 8),
                  FilledButton.tonalIcon(
                    onPressed: _busy ? null : _toggleRecording,
                    icon: Icon(
                      _recording ? Icons.stop_circle_outlined : Icons.mic_none,
                      size: 18,
                    ),
                    label: Text(_recording ? '停止并提交' : '按住说话'),
                  ),
                  const Spacer(),
                  if (s.canSkip)
                    TextButton(onPressed: _skip, child: const Text('跳过')),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _busy ? null : _submit,
                    child: const Text('提交'),
                  ),
                ],
              ),
            ] else ...<Widget>[
              _RevealCard(
                model: widget.turn.modelSentence,
                grade: s.grade,
                saved: s.savedToBook,
                recorded: s.recordedError,
                penalty: s.penalty,
              ),
              const SizedBox(height: 14),
              Row(
                children: <Widget>[
                  TextButton(onPressed: _close, child: const Text('跳过')),
                  const Spacer(),
                  FilledButton(onPressed: _close, child: const Text('继续闯关')),
                ],
              ),
            ],
            if (s.penalty > 0)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  '本轮扣 ${s.penalty} 点（说中文扣点，语法小错不扣）',
                  style: TextStyle(color: AppDesignTokens.textSecondary, fontSize: 12),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _AttemptPills extends StatelessWidget {
  const _AttemptPills({required this.current, required this.total});

  final int current;
  final int total;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        for (int i = 1; i <= total; i++)
          Container(
            margin: const EdgeInsets.only(left: 4),
            width: 22,
            height: 6,
            decoration: BoxDecoration(
              color: i <= current ? AppDesignTokens.brandGreen : AppDesignTokens.softGray,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
      ],
    );
  }
}

class _HintCard extends StatelessWidget {
  const _HintCard({required this.turn});

  final BossSpeakTurn turn;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppDesignTokens.skyLight,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (turn.hintCue.isNotEmpty)
            Text(
              '结构：${turn.hintCue}',
              style: TextStyle(
                color: AppDesignTokens.textPrimary,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          if (turn.keyPhrases.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '可用语块：${turn.keyPhrases.join(' / ')}',
                style: TextStyle(color: AppDesignTokens.textSecondary, fontSize: 13),
              ),
            ),
        ],
      ),
    );
  }
}

class _RevealCard extends StatelessWidget {
  const _RevealCard({
    required this.model,
    required this.grade,
    required this.saved,
    required this.recorded,
    required this.penalty,
  });

  final String model;
  final BossGrade? grade;
  final bool saved;
  final bool recorded;
  final int penalty;

  @override
  Widget build(BuildContext context) {
    final bool clean = grade?.isClean ?? false;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: clean ? AppDesignTokens.selectedSurface : AppDesignTokens.softGray,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            clean ? '说得对，这句地道。' : '地道说法',
            style: TextStyle(
              color: AppDesignTokens.textPrimary,
              fontSize: 13,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            model,
            style: TextStyle(
              color: AppDesignTokens.textPrimary,
              fontSize: 17,
              height: 1.4,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: <Widget>[
              if (saved)
                const _Tag(text: '已收藏到句库')
              else
                const _Tag(text: '待收藏'),
              if (recorded) const _Tag(text: '已记入错句本'),
              if (penalty > 0) _Tag(text: '扣 $penalty 点'),
            ],
          ),
        ],
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(text, style: TextStyle(color: AppDesignTokens.textSecondary, fontSize: 11)),
    );
  }
}
