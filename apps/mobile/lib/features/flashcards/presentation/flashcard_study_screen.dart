import '../../shared/presentation/study_motion.dart';
import '../../shared/presentation/learning_palette.dart';
import '../../ai_tutor/presentation/page_companion.dart';
import 'dart:async';
import '../../shared/presentation/card_motion.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../vocab/presentation/vocab_theme.dart';
import '../data/flashcards_client.dart';
import '../domain/flashcard_models.dart';
import '../flashcards_providers.dart';
import 'flashcard_rarity_badge.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';

final flashcardDetailProvider = FutureProvider.family<
  ({FlashcardCard card, List<FlashcardGrade> attempts}),
  String
>((Ref ref, String id) async {
  final FlashcardsClient client = ref.watch(flashcardsClientProvider);
  return client.card(id);
});

/// `/words/flashcards/:id` — 翻卡：正面插画+单词，背面中文故事+中译英。
class FlashcardStudyScreen extends ConsumerStatefulWidget {
  const FlashcardStudyScreen({super.key, required this.cardId});

  final String cardId;

  @override
  ConsumerState<FlashcardStudyScreen> createState() =>
      _FlashcardStudyScreenState();
}

class _FlashcardStudyScreenState extends ConsumerState<FlashcardStudyScreen> {
  Timer? _poll;
  bool _asked = false;
  bool _retrying = false;
  String _lastStatus = '';

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  void _watch(String status) {
    final bool changed = status != _lastStatus;
    _lastStatus = status;
    if (changed && (status == 'ILLUSTRATED' || status == 'FAILED')) {
      // 出图刚有结果，卡册缩略图需要重取。
      ref.invalidate(flashcardLibraryProvider);
    }
    if (status == 'ILLUSTRATING') {
      _poll ??= Timer.periodic(const Duration(seconds: 6), (Timer t) {
        if (!mounted) return;
        ref.invalidate(flashcardDetailProvider(widget.cardId));
      });
    } else {
      _poll?.cancel();
      _poll = null;
    }
    if (status == 'READY' && !_asked) {
      _asked = true;
      // 成卡时后端已在跑出图；若 RK 未配置会停在 READY，用户可手动重试。
      unawaited(_reillustrate(silent: true));
    }
  }

  Future<void> _reillustrate({bool silent = false}) async {
    if (_retrying) return;
    setState(() => _retrying = true);
    final FlashcardsClient client = ref.read(flashcardsClientProvider);
    try {
      await client.illustrate(widget.cardId);
      if (!mounted) return;
      ref.invalidate(flashcardDetailProvider(widget.cardId));
      if (!silent) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(const SnackBar(content: Text('已提交生成插画，稍候自动刷新')));
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(flashcardErrorMessage(error))));
    } finally {
      if (mounted) setState(() => _retrying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<({FlashcardCard card, List<FlashcardGrade> attempts})> detail =
        ref.watch(flashcardDetailProvider(widget.cardId));
    detail.whenData(
      (record) => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _watch(record.card.status);
      }),
    );
    return Scaffold(
      backgroundColor: LearningPalette.canvas,
      appBar: AppBar(
        leading: secondaryBackLeading(context),
        backgroundColor: LearningPalette.canvas,
        surfaceTintColor: Colors.transparent,
        foregroundColor: LearningPalette.ink,
        title: const Text(
          '单词卡',
          style: TextStyle(fontWeight: FontWeight.w900, fontSize: 19),
        ),
      ),
      body: detail.when(
        loading: () => const Center(
          child: CircularProgressIndicator(strokeWidth: 2.4),
        ),
        error: (Object error, StackTrace _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  flashcardErrorMessage(error),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: LearningPalette.muted),
                ),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: () =>
                      ref.invalidate(flashcardDetailProvider(widget.cardId)),
                  child: const Text('重试'),
                ),
              ],
            ),
          ),
        ),
        data: (record) => _CardBody(
          card: record.card,
          attempts: record.attempts,
          retrying: _retrying,
          onRetryIllustration: () => _reillustrate(),
          onGraded: () =>
              ref.invalidate(flashcardDetailProvider(widget.cardId)),
        ),
      ),
    );
  }
}

class _CardBody extends ConsumerStatefulWidget {
  const _CardBody({
    required this.card,
    required this.attempts,
    required this.onGraded,
    this.retrying = false,
    this.onRetryIllustration,
  });

  final FlashcardCard card;
  final List<FlashcardGrade> attempts;
  final VoidCallback onGraded;
  final bool retrying;
  final VoidCallback? onRetryIllustration;

  @override
  ConsumerState<_CardBody> createState() => _CardBodyState();
}

class _CardBodyState extends ConsumerState<_CardBody>
    with SingleTickerProviderStateMixin implements CompanionSource {
  @override
  Future<CompanionPassage> prepareCompanion() async {
    final card = widget.card;
    final String words = card.words.map((word) => word.lemma).join(', ');
    return CompanionPassage(
      words.isEmpty ? '当前闪卡' : words,
      <String>[
        words,
        if (_showBack) card.storyZh,
      ].join('\n'),
      type: 'review',
      id: card.id,
      page: CompanionPage(
        title: words.isEmpty ? '当前闪卡' : words,
        number: 1,
        total: 1,
        unit: '词',
      ),
    );
  }

  late final AnimationController _flip = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 360),
  );
  bool _showBack = false;
  final TextEditingController _answer = TextEditingController();
  FlashcardGrade? _grade;
  bool _submitting = false;

  @override
  void dispose() {
    _flip.dispose();
    _answer.dispose();
    super.dispose();
  }

  void _toggle() {
    if (MediaQuery.disableAnimationsOf(context)) {
      _flip.value = _showBack ? 0 : 1;
    } else if (_showBack) {
      _flip.reverse();
    } else {
      _flip.forward();
    }
    setState(() => _showBack = !_showBack);
  }

  Future<void> _submit() async {
    final String text = _answer.text.trim();
    if (text.length < 8 || !text.contains(' ')) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('先写一句完整英文（至少 8 个字符、含空格）')));
      return;
    }
    setState(() => _submitting = true);
    final FlashcardsClient client = ref.read(flashcardsClientProvider);
    try {
      final FlashcardGrade grade = await client.attempt(widget.card.id, text);
      if (!mounted) return;
      setState(() {
        _grade = grade;
        _submitting = false;
      });
      widget.onGraded();
      ref.invalidate(flashcardLibraryProvider);
    } catch (error) {
      if (!mounted) return;
      setState(() => _submitting = false);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(flashcardErrorMessage(error))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final FlashcardCard card = widget.card;
    final FlashcardGrade? lastGrade = _grade ?? widget.attempts.firstOrNull;

    final Widget front = RepaintBoundary(child: _CardFront(
      card: card,
      retrying: widget.retrying,
      onRetry: widget.onRetryIllustration,
    ));
    final Widget back = RepaintBoundary(child: _CardBack(card: card));
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: <Widget>[
        StudySwipe(
          key: ValueKey(card.id),
          enabled: !_submitting,
          onSwipe: (_) {
            if (!_flip.isAnimating) _toggle();
          },
          child: AnimatedBuilder(
            animation: _flip,
            builder: (BuildContext context, Widget? _) {
              final double angle =
                  Curves.easeInOutCubic.transform(_flip.value) * math.pi;
              final bool backVisible = angle > math.pi / 2;
              return Transform(
                alignment: Alignment.center,
                transform: Matrix4.identity()
                  ..setEntry(3, 2, 0.0012)
                  ..rotateY(angle),
                child: backVisible
                    ? Transform(
                        alignment: Alignment.center,
                        transform: Matrix4.identity()..rotateY(math.pi),
                        child: back,
                      )
                    : front,
              );
            },
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: <Widget>[
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _toggle,
                icon: const Icon(Icons.flip, size: 18),
                label: Text(_showBack ? '翻回正面' : '翻到背面'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: LearningPalette.accent,
                  side: BorderSide(color: LearningPalette.accent.withValues(alpha: 0.5)),
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        if (_showBack) ...<Widget>[
          _TranslateBox(
            controller: _answer,
            busy: _submitting,
            onSubmit: _submitting ? null : _submit,
          ),
          if (lastGrade != null) ...<Widget>[
            const SizedBox(height: 14),
            CardMotion(identity: lastGrade, child: _GradeCard(grade: lastGrade, words: card.words)),
          ],
        ] else ...<Widget>[
          _StoryHint(card: card),
        ],
      ],
    );
  }
}

class _CardFront extends StatelessWidget {
  const _CardFront({required this.card, this.retrying = false, this.onRetry});

  final FlashcardCard card;
  final bool retrying;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: LearningPalette.panel,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: LearningPalette.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          AspectRatio(
            aspectRatio: 3 / 4,
            child: Stack(
              fit: StackFit.expand,
              children: <Widget>[
                if (card.imageUrl.isNotEmpty)
                  Image.network(
                    card.imageUrl,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const _ScenePlaceholder(),
                  )
                else
                  _ScenePlaceholder(
                    status: card.status,
                    retrying: retrying,
                    onRetry: onRetry,
                  ),
                Positioned(
                  top: 12,
                  left: 12,
                  child: FlashcardRarityBadge(rarity: card.rarity),
                ),
                if (card.dayKey.isNotEmpty)
                  Positioned(
                    top: 16,
                    right: 14,
                    child: Text(
                      card.dayKey,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: Colors.white.withValues(alpha: 0.85),
                        shadows: const <Shadow>[
                          Shadow(blurRadius: 6, color: Colors.black54),
                        ],
                      ),
                    ),
                  ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(14, 26, 14, 14),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: <Color>[
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.55),
                        ],
                      ),
                    ),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: <Widget>[
                        for (int i = 0; i < card.words.length; i += 1)
                          _WordPill(
                            index: i + 1,
                            word: card.words[i],
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
            child: Text(
              '看场景，先回忆这 ${card.words.length} 个词的意思；翻到背面去讲这个故事。',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.5,
                color: LearningPalette.muted,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _WordPill extends StatelessWidget {
  const _WordPill({required this.index, required this.word});

  final int index;
  final FlashcardWord word;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(11),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            '$index',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w900,
              color: LearningPalette.accent,
            ),
          ),
          const SizedBox(width: 5),
          Text(
            word.lemma,
            style: const TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w800,
              color: Color(0xFF0E2B6D),
            ),
          ),
          if (word.ipa.isNotEmpty) ...<Widget>[
            const SizedBox(width: 4),
            Text(
              word.ipa.startsWith('/') ? word.ipa : '/${word.ipa}/',
              style: const TextStyle(fontSize: 10, color: Color(0xFF56677F)),
            ),
          ],
        ],
      ),
    );
  }
}

class _ScenePlaceholder extends StatelessWidget {
  const _ScenePlaceholder({
    this.status = 'READY',
    this.retrying = false,
    this.onRetry,
  });

  final String status;
  final bool retrying;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final bool busy = status == 'ILLUSTRATING' || retrying;
    final bool failed = status == 'FAILED';
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[Color(0xFFFDF6EA), Color(0xFFE9F0F7)],
        ),
      ),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (busy)
              const SizedBox(
                width: 26,
                height: 26,
                child: CircularProgressIndicator(
                  strokeWidth: 2.2,
                  color: Color(0xFF8A9AAE),
                ),
              )
            else
              Icon(
                failed ? Icons.image_not_supported_outlined : Icons.landscape_outlined,
                size: 44,
                color: const Color(0xFFB7C6D8),
              ),
            const SizedBox(height: 12),
            Text(
              busy
                  ? '插画生成中…'
                  : failed
                  ? '插画生成失败'
                  : '还没有插画',
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: Color(0xFF8A9AAE),
              ),
            ),
            if (!busy && onRetry != null) ...<Widget>[
              const SizedBox(height: 10),
              OutlinedButton(
                onPressed: onRetry,
                style: OutlinedButton.styleFrom(
                  foregroundColor: LearningPalette.accent,
                  side: BorderSide(
                    color: LearningPalette.accent.withValues(alpha: 0.5),
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(11),
                  ),
                ),
                child: Text(failed ? '重新生成' : '生成插画'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CardBack extends StatelessWidget {
  const _CardBack({required this.card});

  final FlashcardCard card;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
      decoration: BoxDecoration(
        color: LearningPalette.panel,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: LearningPalette.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(
                '故事 · 中文',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0.4,
                  color: LearningPalette.accent,
                ),
              ),
              const Spacer(),
              Text(
                '${card.words.length} 词',
                style: TextStyle(fontSize: 11, color: LearningPalette.muted),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            card.storyZh,
            style: TextStyle(
              fontSize: 15,
              height: 1.75,
              color: LearningPalette.ink,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: <Widget>[
              Text(
                '要用上：',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: LearningPalette.muted,
                ),
              ),
              const SizedBox(width: 6),
              for (int i = 0; i < card.words.length; i += 1)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Text(
                    _circled(i + 1),
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w900,
                      color: LearningPalette.accent,
                    ),
                  ),
                ),
            ],
          ),
          if (!card.plan.isEmpty) ...<Widget>[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              decoration: BoxDecoration(
                color: LearningPalette.soft,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  for (final (String, String) entry in card.plan.entries)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        '${entry.$1}：${entry.$2}',
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.45,
                          color: LearningPalette.ink,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  static String _circled(int n) => switch (n) {
    1 => '①',
    2 => '②',
    3 => '③',
    4 => '④',
    5 => '⑤',
    _ => '$n',
  };
}

class _StoryHint extends StatelessWidget {
  const _StoryHint({required this.card});

  final FlashcardCard card;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      decoration: BoxDecoration(
        color: LearningPalette.panel,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: LearningPalette.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            '这张卡怎么练',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w900,
              color: LearningPalette.ink,
            ),
          ),
          const SizedBox(height: 8),
          for (final String line in <String>[
            '1. 先看插画，把 ${card.words.length} 个词串成一个荒诞小故事，出声说出来。',
            '2. 翻到背面读中文故事，核对人物、地点、时间。',
            '3. 用英文把故事讲一遍，尽量把每个词都用上，提交看用上了几个。',
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: Text(
                line,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.5,
                  color: LearningPalette.muted,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _TranslateBox extends StatelessWidget {
  const _TranslateBox({
    required this.controller,
    required this.busy,
    required this.onSubmit,
  });

  final TextEditingController controller;
  final bool busy;
  final VoidCallback? onSubmit;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      decoration: BoxDecoration(
        color: LearningPalette.panel,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: LearningPalette.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            '中译英练习',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w900,
              color: LearningPalette.ink,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const Key('flashcard-answer'),
            controller: controller,
            minLines: 4,
            maxLines: 8,
            textCapitalization: TextCapitalization.sentences,
            style: TextStyle(fontSize: 14, height: 1.55, color: LearningPalette.ink),
            decoration: InputDecoration(
              hintText: '用英文把这个故事写出来，尽量用上卡片上的词…',
              hintStyle: TextStyle(fontSize: 13, color: LearningPalette.muted),
              filled: true,
              fillColor: LearningPalette.canvas,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: LearningPalette.line),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: LearningPalette.line),
              ),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            height: 46,
            child: FilledButton(
              key: const Key('flashcard-submit'),
              onPressed: onSubmit,
              style: FilledButton.styleFrom(
                backgroundColor: AppDesignTokens.brandGreenDark,
                foregroundColor: AppDesignTokens.onAccent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(13),
                ),
              ),
              child: busy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppDesignTokens.onAccent,
                      ),
                    )
                  : const Text(
                      '提交批改',
                      style: TextStyle(fontWeight: FontWeight.w900),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GradeCard extends StatelessWidget {
  const _GradeCard({required this.grade, required this.words});

  final FlashcardGrade grade;
  final List<FlashcardWord> words;

  @override
  Widget build(BuildContext context) {
    final Color tone = grade.score >= 85
        ? VocabTheme.mastered
        : grade.score >= 60
        ? LearningPalette.accent
        : const Color(0xFFB45309);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
      decoration: BoxDecoration(
        color: LearningPalette.panel,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: tone.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Text(
                '${grade.score}',
                style: TextStyle(
                  fontSize: 34,
                  fontWeight: FontWeight.w900,
                  height: 1,
                  color: tone,
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 4, left: 2),
                child: Text(
                  '分',
                  style: TextStyle(fontSize: 13, color: tone),
                ),
              ),
              const Spacer(),
              Text(
                grade.full ? '词都覆盖到了' : '还差 ${grade.missed.length} 个词',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: LearningPalette.muted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: <Widget>[
              for (final FlashcardWord word in words)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: grade.missed.contains(word.lemma)
                        ? const Color(0xFFFDECEC)
                        : VocabTheme.masteredSoft,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Text(
                    word.lemma,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: grade.missed.contains(word.lemma)
                          ? const Color(0xFFB42318)
                          : VocabTheme.mastered,
                    ),
                  ),
                ),
            ],
          ),
          if (grade.accuracy.isNotEmpty) ...<Widget>[
            const SizedBox(height: 12),
            _FeedbackLine(label: '准确度', text: grade.accuracy),
          ],
          if (grade.idiom.isNotEmpty) ...<Widget>[
            const SizedBox(height: 6),
            _FeedbackLine(label: '地道度', text: grade.idiom),
          ],
          if (grade.encouragement.isNotEmpty) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              grade.encouragement,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.5,
                fontWeight: FontWeight.w700,
                color: LearningPalette.ink,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _FeedbackLine extends StatelessWidget {
  const _FeedbackLine({required this.label, required this.text});

  final String label;
  final String text;

  @override
  Widget build(BuildContext context) {
    return RichText(
      text: TextSpan(
        style: TextStyle(
          fontSize: 12.5,
          height: 1.5,
          color: LearningPalette.muted,
        ),
        children: <TextSpan>[
          TextSpan(
            text: '$label：',
            style: TextStyle(
              fontWeight: FontWeight.w900,
              color: LearningPalette.ink,
            ),
          ),
          TextSpan(text: text),
        ],
      ),
    );
  }
}
