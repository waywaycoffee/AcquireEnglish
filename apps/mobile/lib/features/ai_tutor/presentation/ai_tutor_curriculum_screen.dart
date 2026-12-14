import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../authentication/presentation/auth_session.dart';
import '../../navigation/presentation/navigation_destination.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../data/tutor_curriculum_client.dart';
import '../domain/tutor_tts_queue.dart';

class _Turn {
  const _Turn({required this.role, required this.text});
  final String role;
  final String text;
}

/// Curriculum mode: 6-state FSM over `/tutor/curriculum/*` with SSE sentences.
class AiTutorCurriculumScreen extends ConsumerStatefulWidget {
  const AiTutorCurriculumScreen({super.key});

  @override
  ConsumerState<AiTutorCurriculumScreen> createState() =>
      _AiTutorCurriculumScreenState();
}

class _AiTutorCurriculumScreenState
    extends ConsumerState<AiTutorCurriculumScreen> {
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final List<_Turn> _turns = <_Turn>[];
  final TutorTtsQueue _ttsQueue = TutorTtsQueue();

  String _state = 'level_test';
  String _uiTitle = '课程模式';
  String _uiHint = '';
  String _liveSubtitle = '';
  List<String> _allowedEvents = <String>[];
  bool _busy = false;
  bool _booting = true;

  TutorCurriculumClient _client() => TutorCurriculumClient(
        apiBaseUrl: ref.read(learningSettingsProvider).resolvedCloudApiBaseUrl,
        authToken: ref.read(authSessionProvider).accessToken,
      );

  static const Map<String, String> _eventLabels = <String, String>{
    'test_done': '测评完成',
    'seg_done': '本段读完',
    'all_read_done': '全文读完→跟读',
    'shadow_done': '跟读完成→对话',
    'convo_end': '结束对话→复盘',
    'to_review': '复习生词',
    'to_new_read': '换新文章',
    'review_done': '复习完成',
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_boot());
    });
  }

  @override
  void dispose() {
    unawaited(_client().abort().catchError((_) => <String, dynamic>{}));
    _ttsQueue.clear();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _boot() async {
    try {
      final Map<String, dynamic> started = await _client().start(reset: true);
      if (!mounted) return;
      setState(() {
        _state = '${started['state'] ?? 'level_test'}';
        _uiTitle = '${started['ui_title'] ?? '课程模式'}';
        _allowedEvents = _asStringList(started['allowed_events']);
        final String enter = '${started['enter_copy'] ?? ''}'.trim();
        _turns
          ..clear()
          ..add(
            _Turn(
              role: 'assistant',
              text: enter.isEmpty
                  ? '课程模式已就绪：定级 → 阅读 → 跟读 → 对话 → 复盘。'
                  : enter,
            ),
          );
        _booting = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _booting = false;
        _turns.add(
          const _Turn(
            role: 'system',
            text: '评测服务暂未开通或需先登录，请稍后重试。',
          ),
        );
      });
    }
  }

  List<String> _asStringList(Object? raw) {
    if (raw is! List) return const <String>[];
    return raw.map((Object? e) => '$e').where((String s) => s.isNotEmpty).toList();
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent + 80,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _send() async {
    final String text = _input.text.trim();
    if (text.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _liveSubtitle = '';
      _uiHint = '';
      _turns.add(_Turn(role: 'user', text: text));
    });
    _input.clear();
    _scrollToEnd();
    _ttsQueue.reset();

    final StringBuffer replyBuf = StringBuffer();
    try {
      await for (final Map<String, dynamic> ev in _client().chatStream(text: text)) {
        if (!mounted) return;
        final String type = '${ev['type'] ?? ''}';
        if (type == 'meta') {
          setState(() {
            _state = '${ev['state'] ?? _state}';
            _uiTitle = '${ev['ui_title'] ?? _uiTitle}';
            _uiHint = '${ev['ui_hint'] ?? ''}'.trim();
          });
        } else if (type == 'delta') {
          final String delta = '${ev['text'] ?? ''}';
          replyBuf.write(delta);
          setState(() => _liveSubtitle = replyBuf.toString());
        } else if (type == 'sentence') {
          final String sentence = '${ev['text'] ?? ''}'.trim();
          if (sentence.isNotEmpty) {
            _ttsQueue.enqueue(sentence);
            // Text+subtitle first; DH TTS can consume queue later.
          }
        } else if (type == 'end') {
          final String reply = '${ev['reply'] ?? replyBuf}'.trim();
          final bool cancelled = ev['cancelled'] == true;
          setState(() {
            _state = '${ev['state'] ?? _state}';
            _uiTitle = '${ev['ui_title'] ?? _uiTitle}';
            _liveSubtitle = '';
            _turns.add(
              _Turn(
                role: 'assistant',
                text: reply.isEmpty
                    ? (cancelled ? '已打断。' : '评测服务暂未开通，请稍后重试。')
                    : reply,
              ),
            );
            if (_uiHint.isNotEmpty) {
              _turns.add(_Turn(role: 'system', text: _uiHint));
            }
            _busy = false;
          });
          final Map<String, dynamic> st = await _client().state();
          if (mounted) {
            setState(() {
              _allowedEvents = _asStringList(st['allowed_events']);
            });
          }
        }
        _scrollToEnd();
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _liveSubtitle = '';
        _turns.add(
          const _Turn(
            role: 'assistant',
            text: '评测服务暂未开通或网络异常，请稍后重试。',
          ),
        );
      });
    } finally {
      if (mounted && _busy) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _fireEvent(String name) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final Map<String, dynamic> res = await _client().event(name);
      if (!mounted) return;
      final String transition = '${res['transition_copy'] ?? ''}'.trim();
      final String enter = '${res['enter_copy'] ?? ''}'.trim();
      setState(() {
        _state = '${res['state'] ?? _state}';
        _uiTitle = '${res['ui_title'] ?? _uiTitle}';
        _allowedEvents = _asStringList(res['allowed_events']);
        if (transition.isNotEmpty) {
          _turns.add(_Turn(role: 'system', text: transition));
        }
        if (enter.isNotEmpty) {
          _turns.add(_Turn(role: 'assistant', text: enter));
        }
        _busy = false;
      });
      _scrollToEnd();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _turns.add(
          const _Turn(role: 'system', text: '当前环节不支持该操作，请稍后重试。'),
        );
      });
    }
  }

  Future<void> _abort() async {
    _ttsQueue.clear();
    await _client().abort().catchError((_) => <String, dynamic>{});
    if (!mounted) return;
    setState(() {
      _busy = false;
      _liveSubtitle = '';
      _turns.add(const _Turn(role: 'system', text: '已打断当前生成。'));
    });
  }

  @override
  Widget build(BuildContext context) {
    return PadScaffold(
      currentDestination: AppNavDestination.aiTutor,
      showContinueLearning: false,
      backgroundColor: AppDesignTokens.softWhite,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 16, 4),
              child: Row(
                children: <Widget>[
                  IconButton(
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
                          '课程模式 · $_uiTitle',
                          style: TextStyle(
                            color: AppDesignTokens.textPrimary,
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          _state == 'level_test' ? '先完成定级，再开始适合你的课程。' : '完成评分后，练习会加入复习计划。',
                          style: TextStyle(
                            color: AppDesignTokens.textSecondary,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (_busy)
                    TextButton(
                      onPressed: () => unawaited(_abort()),
                      child: Text(
                        '打断',
                        style: TextStyle(
                          color: AppDesignTokens.dangerText,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (_allowedEvents.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    for (final String ev in _allowedEvents)
                      ActionChip(
                        label: Text(
                          _eventLabels[ev] ?? ev,
                          style: TextStyle(
                            color: AppDesignTokens.textPrimary,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        backgroundColor: AppDesignTokens.appWhite,
                        side: BorderSide(color: AppDesignTokens.borderGray),
                        onPressed: _busy ? null : () => unawaited(_fireEvent(ev)),
                      ),
                  ],
                ),
              ),
            Expanded(
              child: _booting
                  ? Center(
                      child: CircularProgressIndicator(
                        color: AppDesignTokens.navAccent,
                      ),
                    )
                  : ListView.builder(
                      controller: _scroll,
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                      itemCount: _turns.length + (_liveSubtitle.isEmpty ? 0 : 1),
                      itemBuilder: (BuildContext context, int index) {
                        if (index >= _turns.length) {
                          return _Bubble(
                            role: 'assistant',
                            text: _liveSubtitle,
                            streaming: true,
                          );
                        }
                        final _Turn t = _turns[index];
                        return _Bubble(role: t.role, text: t.text);
                      },
                    ),
            ),
            if (_ttsQueue.length > 0)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  '待播句子 ${_ttsQueue.length}（字幕优先，TTS 队列已就绪）',
                  style: TextStyle(
                    color: AppDesignTokens.textSecondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: TextField(
                      controller: _input,
                      enabled: !_busy,
                      style: TextStyle(color: AppDesignTokens.textPrimary),
                      decoration: InputDecoration(
                        hintText: '输入回答…',
                        hintStyle: TextStyle(color: AppDesignTokens.textSecondary),
                        filled: true,
                        fillColor: AppDesignTokens.appWhite,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: AppDesignTokens.borderGray),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: AppDesignTokens.borderGray),
                        ),
                      ),
                      onSubmitted: (_) => unawaited(_send()),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _busy ? null : () => unawaited(_send()),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppDesignTokens.navAccent,
                      foregroundColor: AppDesignTokens.onAccent,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text(
                      '发送',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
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

class _Bubble extends StatelessWidget {
  const _Bubble({
    required this.role,
    required this.text,
    this.streaming = false,
  });

  final String role;
  final String text;
  final bool streaming;

  @override
  Widget build(BuildContext context) {
    final bool mine = role == 'user';
    final bool system = role == 'system';
    final Color bg = system
        ? AppDesignTokens.softGray
        : mine
            ? AppDesignTokens.navAccentSoft
            : AppDesignTokens.appWhite;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.82,
        ),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppDesignTokens.borderGray),
        ),
        child: Text(
          streaming ? '$text▌' : text,
          style: TextStyle(
            color: AppDesignTokens.textPrimary,
            fontSize: system ? 12 : 14,
            fontWeight: system ? FontWeight.w600 : FontWeight.w500,
            height: 1.35,
          ),
        ),
      ),
    );
  }
}
