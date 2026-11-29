import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../router/app_router.dart';
import '../../daily_review/presentation/daily_review_provider.dart';
import '../../sync/presentation/daily_feed_provider.dart';
import '../domain/vocabulary_placement_adaptive.dart';
import '../domain/vocabulary_placement_estimate.dart';
import '../domain/vocabulary_placement_scoring.dart';
import 'vocabulary_placement_provider.dart';

class VocabularyPlacementScreen extends ConsumerStatefulWidget {
  const VocabularyPlacementScreen({
    super.key,
    this.forJourney = false,
    this.firstOpen = false,
    this.retest = false,
  });

  final bool forJourney;

  /// After onboarding / cold offer: skippable, finish or skip goes home.
  final bool firstOpen;

  /// Clear previous estimate before starting a fresh adaptive run.
  final bool retest;

  @override
  ConsumerState<VocabularyPlacementScreen> createState() =>
      _VocabularyPlacementScreenState();
}

class _VocabularyPlacementScreenState
    extends ConsumerState<VocabularyPlacementScreen> {
  late Future<AdaptivePlacementEngine> _engineFuture;
  AdaptivePlacementEngine? _engine;
  PlacementQuestion? _question;
  bool _saving = false;
  int? _estimate;
  PlacementAnswerKind? _lastKind;
  String? _feedbackCorrectDef;
  bool _awaitingFeedback = false;

  @override
  void initState() {
    super.initState();
    _engineFuture = _bootstrap();
  }

  Future<AdaptivePlacementEngine> _bootstrap() async {
    if (widget.retest) {
      await ref
          .read(vocabularyPlacementProvider.notifier)
          .clearEstimateForRetest();
    }
    final String level = ref.read(learningPreferencesProvider).level;
    final List<PlacementRow> bands = await ref
        .read(vocabularyPlacementProvider.notifier)
        .loadQuestions();
    final AdaptivePlacementEngine engine = AdaptivePlacementEngine(
      bands: parsePlacementBands(bands),
      startingEstimate: startingVocabEstimateForLevel(level),
    );
    if (engine.bands.isEmpty) {
      throw StateError('词库未返回测试题');
    }
    _engine = engine;
    _question = engine.nextQuestion();
    if (_question == null) {
      throw StateError('词库未返回可用题目');
    }
    return engine;
  }

  Future<void> _save(int estimate) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final AdaptivePlacementEngine? engine = _engine;
      await ref
          .read(vocabularyPlacementProvider.notifier)
          .saveEstimate(
            estimate,
            requireRecommendations: !widget.forJourney,
            knownFromTest: engine?.knownFromTest ?? const <String>[],
            missedFromTest: engine?.missedFromTest ?? const <String>[],
            bands: engine?.bands ?? const <PlacementBandPool>[],
          );
      int lighted = 0;
      try {
        lighted = await ref
            .read(dailyReviewProvider.notifier)
            .applyPlacementMasteryLightup();
      } catch (_) {
        lighted = 0;
      }
      if (mounted) {
        setState(() => _estimate = estimate);
        final PlacementRow profile = ref.read(vocabularyPlacementProvider);
        final int knownCount =
            (profile['lightedCount'] as int?) ??
            (profile['learnedWords'] as List<dynamic>? ?? const <dynamic>[])
                .length;
        final String syncHint =
            lighted > 0 ? '（词书同步 $lighted）' : '';
        final String message = knownCount > 0
            ? '已根据水平先点亮约 $knownCount 个已掌握词$syncHint；复习忘记会自动熄灭。'
            : '水平已保存。后续学会的词会点亮；忘记会熄灭。';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message)),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              widget.forJourney
                  ? '测试结果保存失败，请重试。'
                  : '推荐词库加载失败，请检查网络后重试。',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _retest() async {
    if (_saving || _awaitingFeedback) return;
    setState(() {
      _saving = true;
      _estimate = null;
      _question = null;
      _engine = null;
      _lastKind = null;
      _feedbackCorrectDef = null;
      _awaitingFeedback = false;
    });
    try {
      await ref
          .read(vocabularyPlacementProvider.notifier)
          .clearEstimateForRetest();
      if (!mounted) return;
      setState(() => _engineFuture = _bootstrap());
    } finally {
      if (mounted) setState(() => _saving = false);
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

  Future<void> _answer(PlacementAnswerKind kind) async {
    final AdaptivePlacementEngine? engine = _engine;
    final PlacementQuestion? question = _question;
    if (engine == null || question == null || _awaitingFeedback) return;

    setState(() {
      _awaitingFeedback = true;
      _lastKind = kind;
      // Only reveal key after a wrong guess; 「不认识」 stays soft.
      _feedbackCorrectDef = kind == PlacementAnswerKind.wrong
          ? question.definitionCn
          : null;
    });
    engine.recordAnswer(question: question, kind: kind);

    await Future<void>.delayed(const Duration(milliseconds: 750));
    if (!mounted) return;

    final PlacementQuestion? next = engine.isComplete
        ? null
        : engine.nextQuestion();
    setState(() {
      _question = next;
      _awaitingFeedback = false;
      _lastKind = null;
      _feedbackCorrectDef = null;
      if (next == null) {
        _estimate = null; // force save CTA on result page
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final String level = ref.watch(learningPreferencesProvider).level;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.firstOpen ? '先测一下词汇量' : '英语词汇量测试'),
        actions: <Widget>[
          if (!widget.forJourney)
            TextButton(
              onPressed: _saving || _awaitingFeedback
                  ? null
                  : () => _leave(skipped: true),
              child: const Text('稍后测试'),
            ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: FutureBuilder<AdaptivePlacementEngine>(
            future: _engineFuture,
            builder:
                (
                  BuildContext context,
                  AsyncSnapshot<AdaptivePlacementEngine> snapshot,
                ) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const CircularProgressIndicator();
                  }
                  if (snapshot.hasError) {
                    final String detail = snapshot.error.toString();
                    return Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          FilledButton(
                            onPressed: () => setState(
                              () => _engineFuture = _bootstrap(),
                            ),
                            child: const Text('题目加载失败，重新加载'),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            detail.length > 160
                                ? '${detail.substring(0, 160)}…'
                                : detail,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    );
                  }
                  final AdaptivePlacementEngine engine = snapshot.requireData;
                  final PlacementQuestion? question = _question;
                  if (question == null || engine.isComplete) {
                    final int estimate = engine.finalEstimate;
                    return Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(
                            '估计能认识约 $estimate 个词',
                            style: Theme.of(context).textTheme.headlineSmall,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '从你选择的水平「${level.isEmpty ? '未设置' : level}」起步，'
                            ' 四选一 +「不认识」；猜错会压低瞎蒙，不认识不算蒙题。'
                            ' 共作答 ${engine.asked} 题。'
                            ' 保存后会先点亮你多半已掌握的词；复习忘记会熄灭。'
                            ' 范围 $kPlacementEstimateMin–'
                            '${_formatEstimateCap(kPlacementEstimateMax)}。',
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 16),
                          if (widget.firstOpen) ...<Widget>[
                            const Text(
                              '测完后推荐更准。也可以稍后测试，下次打开还会提醒。',
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 12),
                          ],
                          FilledButton(
                            onPressed: _saving
                                ? null
                                : _estimate != null
                                ? () => _leave()
                                : () => _save(estimate),
                            child: Text(
                              _saving
                                  ? (widget.forJourney
                                        ? '正在保存结果'
                                        : '正在加载推荐词')
                                  : _estimate == null
                                  ? (widget.forJourney
                                        ? '保存测试结果'
                                        : '保存结果并生成推荐词库')
                                  : (widget.firstOpen
                                        ? '开始今日学习'
                                        : widget.forJourney
                                        ? '继续今日学习'
                                        : '前往背单词'),
                            ),
                          ),
                          const SizedBox(height: 8),
                          OutlinedButton(
                            onPressed: _saving
                                ? null
                                : () => unawaited(_retest()),
                            child: const Text('觉得不准 · 重新测试'),
                          ),
                          if (widget.firstOpen && _estimate == null) ...<Widget>[
                            const SizedBox(height: 8),
                            TextButton(
                              onPressed: _saving
                                  ? null
                                  : () => _leave(skipped: true),
                              child: const Text('稍后测试，先去首页'),
                            ),
                          ],
                        ],
                      ),
                    );
                  }

                  final double progress = engine.maxQuestions == 0
                      ? 0
                      : engine.asked / engine.maxQuestions;
                  final ColorScheme colors = Theme.of(context).colorScheme;
                  return ListView(
                    shrinkWrap: true,
                    padding: const EdgeInsets.all(24),
                    children: <Widget>[
                      LinearProgressIndicator(value: progress.clamp(0.0, 1.0)),
                      const SizedBox(height: 10),
                      Text(
                        '第 ${engine.asked + 1} / ${engine.maxQuestions} 题'
                        ' · 起点 $level'
                        ' · 当前估计约 ${estimateVocabFromPlacementScore(engine.estimate)}',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        question.word,
                        style: Theme.of(context).textTheme.headlineMedium,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '选出对应中文含义',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 12),
                      if (_awaitingFeedback && _lastKind != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: switch (_lastKind!) {
                                PlacementAnswerKind.correct =>
                                  colors.primaryContainer,
                                PlacementAnswerKind.wrong =>
                                  colors.errorContainer,
                                PlacementAnswerKind.unknown =>
                                  colors.surfaceContainerHighest,
                              }.withValues(alpha: 0.85),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              child: Text(
                                switch (_lastKind!) {
                                  PlacementAnswerKind.correct => '正确',
                                  PlacementAnswerKind.wrong =>
                                    '不对，正确答案：${_feedbackCorrectDef ?? question.definitionCn}',
                                  PlacementAnswerKind.unknown => '已记为不认识',
                                },
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: switch (_lastKind!) {
                                    PlacementAnswerKind.correct =>
                                      colors.onPrimaryContainer,
                                    PlacementAnswerKind.wrong =>
                                      colors.onErrorContainer,
                                    PlacementAnswerKind.unknown =>
                                      colors.onSurface,
                                  },
                                ),
                              ),
                            ),
                          ),
                        ),
                      for (final String choice in question.choices)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: OutlinedButton(
                            onPressed: _awaitingFeedback
                                ? null
                                : () => unawaited(
                                    _answer(
                                      choice == question.definitionCn
                                          ? PlacementAnswerKind.correct
                                          : PlacementAnswerKind.wrong,
                                    ),
                                  ),
                            style: OutlinedButton.styleFrom(
                              foregroundColor:
                                  _awaitingFeedback &&
                                      choice == question.definitionCn
                                  ? colors.primary
                                  : null,
                              side: _awaitingFeedback &&
                                      choice == question.definitionCn
                                  ? BorderSide(color: colors.primary, width: 2)
                                  : null,
                            ),
                            child: Text(choice, textAlign: TextAlign.center),
                          ),
                        ),
                      TextButton(
                        onPressed: _awaitingFeedback
                            ? null
                            : () => unawaited(
                                _answer(PlacementAnswerKind.unknown),
                              ),
                        child: const Text('不认识'),
                      ),
                    ],
                  );
                },
          ),
        ),
      ),
    );
  }
}

String _formatEstimateCap(int value) {
  if (value >= 1000) {
    final double k = value / 1000;
    final String s = k == k.roundToDouble()
        ? '${k.toInt()}'
        : k.toStringAsFixed(1);
    return '${s}k';
  }
  return '$value';
}
