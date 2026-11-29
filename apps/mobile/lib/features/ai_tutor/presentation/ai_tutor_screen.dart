import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../authentication/presentation/auth_session.dart';
import '../../digital_human/data/guided_lesson_client.dart';
import '../../digital_human/presentation/guided_lesson_layer.dart';
import '../../learn_loop/data/learn_loop_client.dart';
import '../../navigation/presentation/navigation_destination.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';
import '../../shared/presentation/tab_switch_placeholder.dart';

class _ChatTurn {
  const _ChatTurn({required this.role, required this.text});
  final String role; // user | assistant | system
  final String text;
}

class _StarterMaterial {
  const _StarterMaterial({
    required this.materialType,
    required this.materialId,
    required this.label,
  });
  final String materialType;
  final String materialId;
  final String label;
}

/// Native AI tutor MVP: ECS ask → guided lesson → today record.
///
/// Replaces the temporary WebView DeepTutor harness for shippable MVP.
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
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final List<_ChatTurn> _turns = <_ChatTurn>[];

  String _status = '正在准备 AI 导师…';
  String? _tutorSessionId;
  String _materialId = '';
  String _materialType = '';
  bool _busy = false;
  bool _booting = true;
  bool _paintReady = false;
  Map<String, dynamic>? _today;
  List<_StarterMaterial> _starters = const <_StarterMaterial>[
    _StarterMaterial(
      materialType: 'chunk',
      materialId: 'it_turns_out',
      label: '语块 · it turns out',
    ),
    _StarterMaterial(
      materialType: 'word',
      materialId: 'library',
      label: '单词 · library',
    ),
    _StarterMaterial(
      materialType: 'reading',
      materialId: 'generic',
      label: '阅读泛讲',
    ),
  ];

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
    _materialId = widget.materialId.trim();
    _materialType = widget.materialType.trim();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() => _paintReady = true);
      unawaited(_boot());
    });
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _boot() async {
    setState(() {
      _booting = true;
      _status = '正在准备 AI 导师…';
    });
    try {
      final LearnLoopClient client = _loop();
      final List<Future<void>> jobs = <Future<void>>[
        () async {
          try {
            final List<Map<String, dynamic>> scripts =
                await _guided().listScripts();
            if (scripts.isEmpty) return;
            final List<_StarterMaterial> next = <_StarterMaterial>[];
            for (final Map<String, dynamic> row in scripts) {
              final String mid = '${row['material_id'] ?? ''}'.trim();
              final String mtype = '${row['material_type'] ?? ''}'.trim();
              final String title = '${row['title'] ?? ''}'.trim();
              if (mid.isEmpty || mtype.isEmpty) continue;
              next.add(
                _StarterMaterial(
                  materialType: mtype,
                  materialId: mid,
                  label: title.isEmpty ? '$mtype · $mid' : title,
                ),
              );
            }
            if (next.isNotEmpty) {
              _starters = next.take(6).toList(growable: false);
            }
          } catch (_) {}
        }(),
        () async {
          try {
            _today = await client.today();
          } catch (_) {}
        }(),
        () async {
          try {
            final Map<String, dynamic> started = await client.startTutorSession(
              materialId: _materialId,
              intent: _materialType.isEmpty ? 'general' : _materialType,
            );
            _tutorSessionId = '${started['session_id'] ?? ''}'.trim();
          } catch (_) {}
        }(),
      ];
      await Future.wait(jobs);
    } finally {
      if (mounted) {
        final String focus = _materialId.isEmpty
            ? '通用答疑'
            : '${_materialType.isEmpty ? '素材' : _materialType}/$_materialId';
        _turns
          ..clear()
          ..add(
            _ChatTurn(
              role: 'assistant',
              text:
                  '你好，我是 AI 导师。当前焦点：$focus。\n'
                  '推荐点上方「数字人语音答疑」：按住麦克风轮流提问；也可在下方文字提问，或走「数字人精讲」跟读。',
            ),
          );
        setState(() {
          _booting = false;
          _status = _todayOralLabel();
        });
      }
    }
  }

  String _todayOralLabel() {
    final Map<String, dynamic>? t = _today;
    if (t == null) return '今日学习环就绪';
    final bool guided = t['guided_done'] == true;
    final bool tutor = t['tutor_done'] == true;
    if (guided && tutor) return '今日：精讲与导师均已记录';
    if (guided) return '今日：精讲已完成，可继续问导师';
    if (tutor) return '今日：导师已互动，可补精讲跟读';
    return '今日学习环待完成';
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

  Future<void> _refreshToday() async {
    try {
      final Map<String, dynamic> today = await _loop().today();
      if (!mounted) return;
      setState(() {
        _today = today;
        _status = _todayOralLabel();
      });
    } catch (_) {}
  }

  Future<void> _send([String? preset]) async {
    final String text = (preset ?? _input.text).trim();
    if (text.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _turns.add(_ChatTurn(role: 'user', text: text));
      _status = '导师思考中…';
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
        materialId: _materialId,
        materialType: _materialType,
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
      await _refreshToday();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _turns.add(
          const _ChatTurn(
            role: 'assistant',
            text: '评测服务暂未开通或网络异常，请稍后重试。也可先点「数字人精讲」。',
          ),
        );
        _busy = false;
        _status = '请稍后重试';
      });
    }
    _scrollToEnd();
  }

  Future<void> _openGuided() async {
    final String materialId =
        _materialId.isNotEmpty ? _materialId : 'it_turns_out';
    final String materialType =
        _materialType.isNotEmpty ? _materialType : 'chunk';
    await showGuidedLessonLayer(
      context,
      materialType: materialType,
      materialId: materialId,
    );
    if (!mounted) return;
    setState(() {
      _turns.add(
        const _ChatTurn(
          role: 'system',
          text: '已结束一轮数字人精讲。下方可查看今日记录，或继续提问深挖。',
        ),
      );
    });
    await _refreshToday();
    _scrollToEnd();
  }

  Future<void> _generateQuiz() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final String mid =
          _materialId.isNotEmpty ? _materialId : 'it_turns_out';
      await _loop().saveQuizItem(
        sourceMaterialId: mid,
        stem: '用自己的话解释「$mid」并造一句英文。',
        answer: mid,
        itemType: 'open',
      );
      if (!mounted) return;
      setState(() {
        _turns.add(
          _ChatTurn(
            role: 'assistant',
            text: '已生成一道练习并写入学习环：用自己的话解释「$mid」并造一句英文。'
                '答完后可点「数字人精讲」跟读巩固。',
          ),
        );
        _busy = false;
      });
      await _refreshToday();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _turns.add(
          const _ChatTurn(
            role: 'assistant',
            text: '题目写入失败，请先登录后重试。',
          ),
        );
      });
    }
    _scrollToEnd();
  }

  void _selectStarter(_StarterMaterial item) {
    setState(() {
      _materialId = item.materialId;
      _materialType = item.materialType;
      _turns.add(
        _ChatTurn(
          role: 'system',
          text: '已锚定素材：${item.label}',
        ),
      );
      _status = '素材：${item.materialType}/${item.materialId}';
    });
    _scrollToEnd();
    unawaited(
      _send('请用中文简要讲解「${item.materialId}」的核心用法，并给一句跟读例句。'),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_paintReady) {
      return const TabSwitchPlaceholder(
        destination: AppNavDestination.aiTutor,
        title: '导师',
      );
    }
    return PadScaffold(
      currentDestination: AppNavDestination.aiTutor,
      showContinueLearning: false,
      topBar: PadTopBar(
        title: 'AI 导师',
        subtitle: _status,
      ),
      body: Column(
        children: <Widget>[
          if (_booting)
            LinearProgressIndicator(
              minHeight: 2,
              color: AppDesignTokens.brandGreen,
              backgroundColor: AppDesignTokens.softGray,
            ),
          _TodayStrip(today: _today, onRefresh: _refreshToday),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _busy
                    ? null
                    : () => unawaited(
                          context.push('/digital-human?scenario=tutor_qa'),
                        ),
                style: FilledButton.styleFrom(
                  backgroundColor: AppDesignTokens.brandGreen,
                  foregroundColor: AppDesignTokens.onAccent,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                icon: const Icon(Icons.record_voice_over_rounded, size: 20),
                label: const Text('数字人语音答疑 · 按住轮流提问'),
              ),
            ),
          ),
          _StarterRow(
            items: _starters,
            selectedId: _materialId,
            onSelect: _selectStarter,
          ),
          Expanded(
            child: ListView.builder(
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              itemCount: _turns.length,
              itemBuilder: (BuildContext context, int index) {
                return _Bubble(turn: _turns[index]);
              },
            ),
          ),
          _ActionBar(
            busy: _busy,
            onGuided: () => unawaited(_openGuided()),
            onQuiz: () => unawaited(_generateQuiz()),
            onGoal: () => unawaited(context.push('/learning-goal')),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: TextField(
                      controller: _input,
                      minLines: 1,
                      maxLines: 4,
                      enabled: !_busy,
                      style: TextStyle(color: AppDesignTokens.textPrimary),
                      decoration: InputDecoration(
                        hintText: '问用法、对比近义、求例句…',
                        hintStyle:
                            TextStyle(color: AppDesignTokens.textSecondary),
                        filled: true,
                        fillColor: AppDesignTokens.appWhite,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide:
                              BorderSide(color: AppDesignTokens.borderGray),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide:
                              BorderSide(color: AppDesignTokens.borderGray),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                      ),
                      onSubmitted: (_) => unawaited(_send()),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _busy ? null : () => unawaited(_send()),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppDesignTokens.brandGreen,
                      foregroundColor: AppDesignTokens.onAccent,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                    ),
                    child: const Text('发送'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TodayStrip extends StatelessWidget {
  const _TodayStrip({required this.today, required this.onRefresh});

  final Map<String, dynamic>? today;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    final Map<String, dynamic> t = today ?? const <String, dynamic>{};
    final bool guided = t['guided_done'] == true;
    final bool tutor = t['tutor_done'] == true;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 10, 16, 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppDesignTokens.borderGray),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              '今日记录 · 精讲${guided ? '✓' : '·'}  导师${tutor ? '✓' : '·'}  '
              '节点 ${t['dh_nodes'] ?? 0} · 会话 ${t['dh_sessions'] ?? 0}',
              style: TextStyle(
                color: AppDesignTokens.textSecondary,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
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

class _StarterRow extends StatelessWidget {
  const _StarterRow({
    required this.items,
    required this.selectedId,
    required this.onSelect,
  });

  final List<_StarterMaterial> items;
  final String selectedId;
  final ValueChanged<_StarterMaterial> onSelect;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
        itemCount: items.length,
        separatorBuilder: (BuildContext context, int index) =>
            const SizedBox(width: 8),
        itemBuilder: (BuildContext context, int index) {
          final _StarterMaterial item = items[index];
          final bool selected = item.materialId == selectedId;
          return ChoiceChip(
            label: Text(item.label),
            selected: selected,
            onSelected: (_) => onSelect(item),
            selectedColor: AppDesignTokens.brandGreen.withValues(alpha: 0.25),
            backgroundColor: AppDesignTokens.appWhite,
            labelStyle: TextStyle(
              color: selected
                  ? AppDesignTokens.brandGreenDark
                  : AppDesignTokens.textSecondary,
              fontWeight: FontWeight.w700,
              fontSize: 12,
            ),
            side: BorderSide(color: AppDesignTokens.borderGray),
          );
        },
      ),
    );
  }
}

class _ActionBar extends StatelessWidget {
  const _ActionBar({
    required this.busy,
    required this.onGuided,
    required this.onQuiz,
    required this.onGoal,
  });

  final bool busy;
  final VoidCallback onGuided;
  final VoidCallback onQuiz;
  final VoidCallback onGoal;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: <Widget>[
          FilledButton.icon(
            onPressed: busy ? null : onGuided,
            style: FilledButton.styleFrom(
              backgroundColor: AppDesignTokens.brandGreen,
              foregroundColor: AppDesignTokens.onAccent,
            ),
            icon: const Icon(Icons.record_voice_over_rounded, size: 18),
            label: const Text('数字人精讲'),
          ),
          OutlinedButton.icon(
            onPressed: busy ? null : onQuiz,
            style: OutlinedButton.styleFrom(
              foregroundColor: AppDesignTokens.textPrimary,
              side: BorderSide(color: AppDesignTokens.borderGray),
            ),
            icon: const Icon(Icons.quiz_outlined, size: 18),
            label: const Text('生成练习'),
          ),
          OutlinedButton.icon(
            onPressed: onGoal,
            style: OutlinedButton.styleFrom(
              foregroundColor: AppDesignTokens.textPrimary,
              side: BorderSide(color: AppDesignTokens.borderGray),
            ),
            icon: const Icon(Icons.flag_outlined, size: 18),
            label: const Text('学习目标'),
          ),
        ],
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.turn});

  final _ChatTurn turn;

  @override
  Widget build(BuildContext context) {
    final bool mine = turn.role == 'user';
    final bool system = turn.role == 'system';
    final Color bg = system
        ? AppDesignTokens.softGray
        : mine
            ? AppDesignTokens.brandGreen.withValues(alpha: 0.18)
            : AppDesignTokens.appWhite;
    final Alignment align =
        mine ? Alignment.centerRight : Alignment.centerLeft;
    return Align(
      alignment: align,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.86,
        ),
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppDesignTokens.borderGray),
        ),
        child: Text(
          turn.text,
          style: TextStyle(
            color: AppDesignTokens.textPrimary,
            height: 1.45,
            fontSize: system ? 13 : 15,
          ),
        ),
      ),
    );
  }
}
