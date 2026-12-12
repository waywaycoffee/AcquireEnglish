import 'dart:async';

import 'package:flutter/material.dart';

import '../../shared/presentation/pad/app_design_tokens.dart';

/// 首领挑战里的一道选择题（听音辨义 / 中义选词）。
class BossQuizQuestion {
  const BossQuizQuestion({
    required this.lemma,
    required this.gloss,
    required this.options,
    required this.correct,
    required this.listen,
  });

  final String lemma;
  final String gloss;
  final List<String> options;

  /// 正确选项文本（与 options 中某一项完全相等）。
  final String correct;

  /// true = 先听发音再选中文；false = 给中文选英文。
  final bool listen;

  bool isCorrect(String picked) => picked == correct;
}

class BossQuizOutcome {
  const BossQuizOutcome({
    required this.asked,
    required this.correct,
    required this.leaks,
  });

  final int asked;
  final int correct;

  /// 答错的词（结算时回到复习队列）。
  final List<String> leaks;

  double get ratio => asked == 0 ? 0 : correct / asked;
}

/// 一段首领题（默认 2 道选择题）。逐题翻页，不判失败、不拦截。
Future<BossQuizOutcome> showBossQuizSegment(
  BuildContext context, {
  required List<BossQuizQuestion> questions,
  required Future<void> Function(String lemma) onPlay,
  String title = '首领考验',
}) async {
  final BossQuizOutcome? result = await showModalBottomSheet<BossQuizOutcome>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppDesignTokens.appWhite,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (BuildContext context) => _BossQuizBody(
      questions: questions,
      onPlay: onPlay,
      title: title,
    ),
  );
  return result ??
      BossQuizOutcome(
        asked: questions.length,
        correct: 0,
        leaks: questions.map((BossQuizQuestion q) => q.lemma).toList(),
      );
}

class _BossQuizBody extends StatefulWidget {
  const _BossQuizBody({
    required this.questions,
    required this.onPlay,
    required this.title,
  });

  final List<BossQuizQuestion> questions;
  final Future<void> Function(String lemma) onPlay;
  final String title;

  @override
  State<_BossQuizBody> createState() => _BossQuizBodyState();
}

class _BossQuizBodyState extends State<_BossQuizBody> {
  int _index = 0;
  int _correct = 0;
  String? _picked;
  final List<String> _leaks = <String>[];

  Future<void> _pick(String option) async {
    if (_picked != null) return;
    final BossQuizQuestion q = widget.questions[_index];
    final bool ok = q.isCorrect(option);
    setState(() {
      _picked = option;
      if (ok) {
        _correct++;
      } else {
        _leaks.add(q.lemma);
      }
    });
    await Future<void>.delayed(const Duration(milliseconds: 620));
    if (!mounted) return;
    if (_index + 1 >= widget.questions.length) {
      Navigator.of(context).pop(
        BossQuizOutcome(
          asked: widget.questions.length,
          correct: _correct,
          leaks: List<String>.from(_leaks),
        ),
      );
      return;
    }
    setState(() {
      _index++;
      _picked = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final BossQuizQuestion q = widget.questions[_index];
    final bool answered = _picked != null;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                const Text('👑', style: TextStyle(fontSize: 18)),
                const SizedBox(width: 6),
                Text(
                  '${widget.title} · ${_index + 1}/${widget.questions.length}',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                    color: AppDesignTokens.textPrimary,
                  ),
                ),
                const Spacer(),
                Text(
                  q.listen ? '听发音选中文' : '看中文选英文',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppDesignTokens.textSecondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (q.listen) ...<Widget>[
              Center(
                child: FilledButton.tonalIcon(
                  onPressed: () => unawaited(widget.onPlay(q.lemma)),
                  icon: const Icon(Icons.volume_up_rounded),
                  label: const Text('播放单词发音'),
                ),
              ),
              const SizedBox(height: 14),
            ] else ...<Widget>[
              Text(
                q.gloss,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                  color: AppDesignTokens.textPrimary,
                ),
              ),
              const SizedBox(height: 14),
            ],
            for (final String option in q.options)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: OutlinedButton(
                  onPressed: answered ? null : () => unawaited(_pick(option)),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(46),
                    backgroundColor: answered && option == q.correct
                        ? AppDesignTokens.successSoft
                        : null,
                    side: BorderSide(
                      color: answered && option == _picked && option != q.correct
                          ? AppDesignTokens.dangerText
                          : AppDesignTokens.borderGray,
                    ),
                  ),
                  child: Text(
                    option,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
