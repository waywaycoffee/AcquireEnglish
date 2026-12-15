import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../router/app_router.dart';
import '../../daily_review/presentation/daily_review_provider.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../sync/data/acquire_api_client.dart';
import '../domain/vocab_yesno.dart';
import 'vocabulary_placement_provider.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';

enum _Phase { guide, quiz, result }

class VocabularyPlacementScreen extends ConsumerStatefulWidget {
  const VocabularyPlacementScreen({
    super.key,
    this.forJourney = false,
    this.firstOpen = false,
    this.retest = false,
    this.testType,
  });

  final bool forJourney;

  /// After onboarding / cold offer: skippable, finish or skip goes home.
  final bool firstOpen;

  /// Clear previous estimate before starting a fresh run.
  final bool retest;

  /// `quick` | `standard`. Defaults: firstOpen/home → quick, else standard.
  final String? testType;

  @override
  ConsumerState<VocabularyPlacementScreen> createState() =>
      _VocabularyPlacementScreenState();
}

class _VocabularyPlacementScreenState
    extends ConsumerState<VocabularyPlacementScreen> {
  _Phase _phase = _Phase.guide;
  late final String _testType;
  VocabYesNoSession? _session;
  final Map<String, String> _answers = <String, String>{};
  int _index = 0;
  bool _busy = false;
  String? _error;
  VocabYesNoResult? _result;
  VocabYesNoFusedEstimate? _fusedPreview;
  bool _saved = false;

  @override
  void initState() {
    super.initState();
    final String raw = (widget.testType ?? '').trim().toLowerCase();
    if (raw == 'quick' || raw == 'standard') {
      _testType = raw;
    } else {
      _testType = widget.firstOpen ? 'quick' : 'standard';
    }
    if (widget.retest) {
      unawaited(
        ref.read(vocabularyPlacementProvider.notifier).clearEstimateForRetest(),
      );
    }
  }

  void _leave({bool skipped = false}) {
    if (widget.firstOpen || skipped) {
      context.go(SGRoute.home.route);
      return;
    }
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(SGRoute.home.route);
    }
  }

  Future<void> _start() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      VocabYesNoSession session;
      try {
        final Map<String, dynamic> payload = await ref
            .read(acquireApiClientProvider)
            .startVocabTest(testType: _testType);
        final List<VocabYesNoItem> items =
            (payload['items'] as List<dynamic>? ?? const <dynamic>[])
                .whereType<Map>()
                .map(
                  (Map row) =>
                      VocabYesNoItem.fromJson(Map<String, dynamic>.from(row)),
                )
                .where((VocabYesNoItem i) => i.word.isNotEmpty)
                .toList(growable: false);
        if (items.isEmpty) throw StateError('empty items');
        session = VocabYesNoSession(
          testId: (payload['test_id'] as String? ?? '').trim(),
          testType: (payload['test_type'] as String? ?? _testType),
          items: items,
          nReal: (payload['n_real'] as num?)?.toInt() ??
              items.where((i) => i.isReal).length,
          nPseudo: (payload['n_pseudo'] as num?)?.toInt() ??
              items.where((i) => !i.isReal).length,
        );
        if (session.testId.isEmpty) throw StateError('missing test_id');
      } catch (_) {
        session = await buildLocalVocabYesNoSession(testType: _testType);
      }
      if (!mounted) return;
      setState(() {
        _session = session;
        _answers.clear();
        _index = 0;
        _result = null;
        _saved = false;
        _phase = _Phase.quiz;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = _shortError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _answer(String yesOrNo) async {
    final VocabYesNoSession? session = _session;
    if (session == null || _busy) return;
    if (_index < 0 || _index >= session.items.length) return;
    final VocabYesNoItem item = session.items[_index];
    _answers[item.word] = yesOrNo;
    if (_index + 1 >= session.items.length) {
      await _finish();
      return;
    }
    setState(() => _index += 1);
  }

  Future<void> _finish() async {
    final VocabYesNoSession? session = _session;
    if (session == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      VocabYesNoResult result;
      try {
        final Map<String, dynamic> payload = await ref
            .read(acquireApiClientProvider)
            .submitVocabTest(
              testId: session.testId,
              testType: session.testType,
              answers: Map<String, String>.from(_answers),
              items: session.items
                  .map((VocabYesNoItem i) => i.toJson())
                  .toList(growable: false),
            );
        result = VocabYesNoResult.fromJson(payload);
      } catch (_) {
        result = scoreVocabYesNo(
          items: session.items,
          answers: Map<String, String>.from(_answers),
        );
      }
      if (!mounted) return;
      final List<VocabYesNoHistoryEntry> prior = _existingHistory();
      final VocabYesNoFusedEstimate fused = fuseVocabYesNoHistory(<
          VocabYesNoHistoryEntry>[
        ...prior,
        VocabYesNoHistoryEntry(
          estimate: result.estimate,
          ciLow: result.ciLow,
          ciHigh: result.ciHigh,
          pf: result.pf,
          reliability: result.reliability,
          nReal: result.nReal,
          testType: _testType,
        ),
      ]);
      setState(() {
        _result = result;
        _fusedPreview = fused;
        _phase = _Phase.result;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = _shortError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  List<VocabYesNoHistoryEntry> _existingHistory() {
    final Object? raw = ref.read(vocabularyPlacementProvider)['yesNoHistory'];
    if (raw is! List) return const <VocabYesNoHistoryEntry>[];
    return raw
        .whereType<Map>()
        .map(
          (Map row) =>
              VocabYesNoHistoryEntry.fromJson(Map<String, dynamic>.from(row)),
        )
        .toList(growable: false);
  }

  Future<void> _save() async {
    final VocabYesNoResult? result = _result;
    if (result == null || _busy || _saved) return;
    setState(() => _busy = true);
    try {
      await ref.read(vocabularyPlacementProvider.notifier).saveEstimate(
            result.estimate,
            requireRecommendations: !widget.forJourney,
            knownFromTest: result.knownWords,
            missedFromTest: result.unknownWords,
            yesNoMeta: <String, dynamic>{
              'ciLow': result.ciLow,
              'ciHigh': result.ciHigh,
              'pf': result.pf,
              'ph': result.ph,
              'pTrue': result.pTrue,
              'cefr': result.cefr,
              'examLabel': result.examLabel,
              'reliability': result.reliability,
              'layerStats': result.layerStats,
              'testType': _testType,
              'nReal': result.nReal,
              'nPseudo': result.nPseudo,
            },
          );
      int lighted = 0;
      try {
        lighted = await ref
            .read(dailyReviewProvider.notifier)
            .applyPlacementMasteryLightup();
      } catch (_) {
        lighted = 0;
      }
      if (!mounted) return;
      setState(() => _saved = true);
      final PlacementRow profile = ref.read(vocabularyPlacementProvider);
      final int knownCount =
          (profile['lightedCount'] as int?) ??
          (profile['learnedWords'] as List<dynamic>? ?? const <dynamic>[])
              .length;
      final String syncHint = lighted > 0 ? '（词书同步 $lighted）' : '';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            knownCount > 0
                ? '已根据水平先点亮约 $knownCount 个已掌握词$syncHint；不认识的词已记入复习。'
                : '水平已保存。不认识的词已记入复习候选。',
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            widget.forJourney
                ? '测试结果保存失败，请重试。'
                : '推荐词库加载失败，请检查网络后重试。',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _retest() async {
    if (_busy) return;
    setState(() {
      _phase = _Phase.guide;
      _session = null;
      _answers.clear();
      _index = 0;
      _result = null;
      _fusedPreview = null;
      _saved = false;
      _error = null;
    });
    // Keep yesNoHistory so the next save can fuse with prior runs.
    await ref
        .read(vocabularyPlacementProvider.notifier)
        .clearEstimateForRetest();
  }

  String _shortError(Object error) {
    if (error is DioException) {
      final Object? detail = error.response?.data;
      if (detail is Map && detail['detail'] != null) {
        return detail['detail'].toString();
      }
      final int? code = error.response?.statusCode;
      if (code == 429) return '测得太频繁了，请稍后再试';
      if (code != null) return '服务异常 HTTP $code';
      return '网络异常，请稍后重试';
    }
    final String text = error.toString();
    return text.length > 120 ? '${text.substring(0, 120)}…' : text;
  }

  @override
  Widget build(BuildContext context) {
    final String title = widget.firstOpen
        ? '先测一下词汇量'
        : (_testType == 'quick' ? '快速词汇筛查' : '词汇量诊断');
    return Scaffold(
      backgroundColor: AppDesignTokens.softWhite,
      appBar: AppBar(
        leading: secondaryBackLeading(context),
        backgroundColor: AppDesignTokens.softWhite,
        title: Text(title),
        actions: <Widget>[
          if (!widget.forJourney && _phase != _Phase.result)
            TextButton(
              onPressed: _busy ? null : () => _leave(skipped: true),
              child: const Text('稍后测试'),
            ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: switch (_phase) {
            _Phase.guide => _buildGuide(),
            _Phase.quiz => _buildQuiz(),
            _Phase.result => _buildResult(),
          },
        ),
      ),
    );
  }

  Widget _buildGuide() {
    final int total = _testType == 'quick' ? 30 : 75;
    final String mins = _testType == 'quick' ? '1–2' : '4–6';
    return ListView(
      padding: const EdgeInsets.all(24),
      children: <Widget>[
        Text(
          '词汇量测试说明',
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                color: AppDesignTokens.textPrimary,
                fontWeight: FontWeight.w700,
              ),
        ),
        const SizedBox(height: 12),
        Text(
          '本次测试里一部分是真实英文单词，一部分是仿照英文拼写构造的假词。\n'
          '请凭第一感觉选择：认识 / 不认识。\n'
          '不要猜测、不要查词典。猜测越多，结果参考价值越低。\n'
          '测试不计时间。约 $total 题，预计 $mins 分钟。',
          style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                color: AppDesignTokens.textSecondary,
                height: 1.5,
              ),
        ),
        const SizedBox(height: 8),
        Text(
          '只测「看到能否识别」，不代表会写会说。结果是统计估计值，会附带置信区间。',
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: AppDesignTokens.textSecondary,
              ),
        ),
        if (_error != null) ...<Widget>[
          const SizedBox(height: 16),
          Text(
            _error!,
            style: TextStyle(color: AppDesignTokens.dangerText),
          ),
        ],
        const SizedBox(height: 24),
        FilledButton(
          onPressed: _busy ? null : () => unawaited(_start()),
          style: FilledButton.styleFrom(
            backgroundColor: AppDesignTokens.navAccent,
            foregroundColor: AppDesignTokens.onAccent,
            minimumSize: const Size.fromHeight(48),
          ),
          child: Text(_busy ? '正在出题…' : '开始答题'),
        ),
        if (widget.firstOpen) ...<Widget>[
          const SizedBox(height: 8),
          TextButton(
            onPressed: _busy ? null : () => _leave(skipped: true),
            child: const Text('稍后测试，先去首页'),
          ),
        ],
      ],
    );
  }

  Widget _buildQuiz() {
    final VocabYesNoSession? session = _session;
    if (session == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final VocabYesNoItem item = session.items[_index];
    final double progress =
        session.items.isEmpty ? 0 : _index / session.items.length;
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          LinearProgressIndicator(
            value: progress.clamp(0.0, 1.0),
            color: AppDesignTokens.navAccent,
            backgroundColor: AppDesignTokens.borderGray,
          ),
          const SizedBox(height: 10),
          Text(
            '第 ${_index + 1} / ${session.items.length} 题',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: AppDesignTokens.textSecondary,
                ),
          ),
          const Spacer(),
          Text(
            item.word,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.displaySmall?.copyWith(
                  color: AppDesignTokens.textPrimary,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.5,
                ),
          ),
          const SizedBox(height: 12),
          Text(
            '认识这个词吗？',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: AppDesignTokens.textSecondary,
                ),
          ),
          const Spacer(),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                _error!,
                textAlign: TextAlign.center,
                style: TextStyle(color: AppDesignTokens.dangerText),
              ),
            ),
          Row(
            children: <Widget>[
              Expanded(
                child: OutlinedButton(
                  onPressed: _busy
                      ? null
                      : () => unawaited(_answer('no')),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppDesignTokens.textPrimary,
                    side: BorderSide(color: AppDesignTokens.borderGray),
                    minimumSize: const Size.fromHeight(52),
                  ),
                  child: const Text('不认识'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  onPressed: _busy
                      ? null
                      : () => unawaited(_answer('yes')),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppDesignTokens.brandGreen,
                    foregroundColor: AppDesignTokens.onAccent,
                    minimumSize: const Size.fromHeight(52),
                  ),
                  child: const Text('认识'),
                ),
              ),
            ],
          ),
          if (_busy)
            const Padding(
              padding: EdgeInsets.only(top: 16),
              child: Center(child: CircularProgressIndicator()),
            ),
        ],
      ),
    );
  }

  Widget _buildResult() {
    final VocabYesNoResult? result = _result;
    if (result == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final VocabYesNoFusedEstimate? fused = _fusedPreview;
    final bool showFuse = fused != null && fused.sampleCount >= 1;
    final int headline = showFuse ? fused.estimate : result.estimate;
    final int ciLow = showFuse ? fused.ciLow : result.ciLow;
    final int ciHigh = showFuse ? fused.ciHigh : result.ciHigh;
    final String cefr = showFuse ? fused.cefr : result.cefr;
    final String examLabel = showFuse ? fused.examLabel : result.examLabel;
    return ListView(
      padding: const EdgeInsets.all(24),
      children: <Widget>[
        Text(
          showFuse && fused.sampleCount > 1 ? '综合接受词汇量' : '预估接受词汇量',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                color: AppDesignTokens.textSecondary,
              ),
        ),
        const SizedBox(height: 6),
        Text(
          '$headline',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.displayMedium?.copyWith(
                color: AppDesignTokens.textPrimary,
                fontWeight: FontWeight.w800,
              ),
        ),
        const SizedBox(height: 6),
        Text(
          '95% 置信区间 [$ciLow, $ciHigh]',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: AppDesignTokens.textSecondary,
              ),
        ),
        if (showFuse) ...<Widget>[
          const SizedBox(height: 8),
          Text(
            fused.sampleCount > 1
                ? '已综合 ${fused.sampleCount} 次测试 · 本次 ${result.estimate}'
                : '首次结果会做保守校正；再测 1–2 次会更稳',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: AppDesignTokens.textSecondary,
                ),
          ),
        ],
        const SizedBox(height: 8),
        Text(
          'CEFR $cefr · $examLabel',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                color: AppDesignTokens.textPrimary,
                fontWeight: FontWeight.w600,
              ),
        ),
        const SizedBox(height: 16),
        DecoratedBox(
          decoration: BoxDecoration(
            color: AppDesignTokens.appWhite,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppDesignTokens.borderGray),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '虚报率 ${(result.pf * 100).toStringAsFixed(0)}% · ${result.reliabilityHint}',
                  style: TextStyle(
                    color: result.pf > 0.2
                        ? AppDesignTokens.dangerText
                        : AppDesignTokens.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  '分层掌握率（本次）',
                  style: TextStyle(
                    color: AppDesignTokens.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                for (final layer in kVocabYesNoLayers)
                  _LayerBar(
                    label: layer.key,
                    value: result.layerStats[layer.key] ?? 0,
                  ),
              ],
            ),
          ),
        ),
        if (result.unknownWords.isNotEmpty) ...<Widget>[
          const SizedBox(height: 16),
          Text(
            '本次不认识（可加入复习）· ${result.unknownWords.length} 个',
            style: TextStyle(
              color: AppDesignTokens.textSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: result.unknownWords
                .take(24)
                .map(
                  (String w) => Chip(
                    label: Text(w),
                    backgroundColor: AppDesignTokens.appWhite,
                    side: BorderSide(color: AppDesignTokens.borderGray),
                    labelStyle: TextStyle(color: AppDesignTokens.textPrimary),
                  ),
                )
                .toList(growable: false),
          ),
        ],
        const SizedBox(height: 20),
        FilledButton(
          onPressed: _busy
              ? null
              : _saved
                  ? () => _leave()
                  : () => unawaited(_save()),
          style: FilledButton.styleFrom(
            backgroundColor: AppDesignTokens.navAccent,
            foregroundColor: AppDesignTokens.onAccent,
            minimumSize: const Size.fromHeight(48),
          ),
          child: Text(
            _busy
                ? (widget.forJourney ? '正在保存结果' : '正在加载推荐词')
                : _saved
                    ? (widget.firstOpen
                        ? '开始今日学习'
                        : widget.forJourney
                            ? '继续今日学习'
                            : '前往背单词')
                    : (widget.forJourney
                        ? '保存综合结果'
                        : '保存综合结果并生成推荐词库'),
          ),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: _busy ? null : () => unawaited(_retest()),
          child: Text(
            showFuse && fused.sampleCount >= 1
                ? '再测一次 · 纳入综合评估'
                : '觉得不准 · 重新测试',
          ),
        ),
        if (widget.firstOpen && !_saved) ...<Widget>[
          const SizedBox(height: 8),
          TextButton(
            onPressed: _busy ? null : () => _leave(skipped: true),
            child: const Text('稍后测试，先去首页'),
          ),
        ],
      ],
    );
  }
}

class _LayerBar extends StatelessWidget {
  const _LayerBar({required this.label, required this.value});

  final String label;
  final double value;

  @override
  Widget build(BuildContext context) {
    final double v = value.clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 96,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                color: AppDesignTokens.textSecondary,
              ),
            ),
          ),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: v,
                minHeight: 10,
                color: AppDesignTokens.brandTeal,
                backgroundColor: AppDesignTokens.softGray,
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 40,
            child: Text(
              '${(v * 100).round()}%',
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: 12,
                color: AppDesignTokens.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
