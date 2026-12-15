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
  Widget? portrait,
  String title = '首领考验',
}) async {
  BossQuizOutcome partial = const BossQuizOutcome(
    asked: 0,
    correct: 0,
    leaks: [],
  );
  final BossQuizOutcome? result = await showModalBottomSheet<BossQuizOutcome>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppDesignTokens.softWhite,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (BuildContext context) => _BossQuizBody(
      onProgress: (v) => partial = v,
      questions: questions,
      onPlay: onPlay,
      title: title,
      portrait: portrait,
    ),
  );
  return result ?? partial;
}

class _BossQuizBody extends StatefulWidget {
  final ValueChanged<BossQuizOutcome> onProgress;
  const _BossQuizBody({
    required this.onProgress,
    required this.questions,
    required this.onPlay,
    required this.title,
    required this.portrait,
  });

  final List<BossQuizQuestion> questions;
  final Future<void> Function(String lemma) onPlay;
  final String title;
  final Widget? portrait;

  @override
  State<_BossQuizBody> createState() => _BossQuizBodyState();
}

class _BossQuizBodyState extends State<_BossQuizBody> {
  int _index = 0;
  int _correct = 0;
  String? _picked;
  final List<String> _leaks = <String>[];
  bool _showHint = false;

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
    widget.onProgress(
      BossQuizOutcome(
        asked: _index + 1,
        correct: _correct,
        leaks: List.of(_leaks),
      ),
    );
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
      _showHint = false;
      _index++;
      _picked = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final BossQuizQuestion q = widget.questions[_index];
    final bool answered = _picked != null;
    final bool okNow = answered && q.isCorrect(_picked!);

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 30),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                widget.portrait ??
                    const Text('👑', style: TextStyle(fontSize: 18)),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '${widget.title} · ${_index + 1}/${widget.questions.length}',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w900,
                      color: AppDesignTokens.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  q.listen && !_showHint ? '听音选英文' : '看中文选英文',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppDesignTokens.textSecondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (q.listen && !_showHint)
              Column(
                children: [
                  Center(
                    child: FilledButton.tonalIcon(
                      onPressed: () => unawaited(widget.onPlay(q.lemma)),
                      icon: const Icon(Icons.volume_up_rounded),
                      label: const Text('播放单词发音'),
                    ),
                  ),
                  TextButton(
                    onPressed: () => setState(() => _showHint = true),
                    child: const Text('不方便听？看释义'),
                  ),
                ],
              )
            else
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 14,
                ),
                decoration: BoxDecoration(
                  color: AppDesignTokens.softGray,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppDesignTokens.borderGray),
                ),
                child: Text(
                  _promptOf(q.gloss),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 24,
                    height: 1.25,
                    fontWeight: FontWeight.w900,
                    color: AppDesignTokens.textPrimary,
                  ),
                ),
              ),
            const SizedBox(height: 6),
            if (answered)
              Padding(
                padding: const EdgeInsets.only(top: 8, bottom: 2),
                child: Text(
                  okNow ? '答对啦！' : '再记一次 · ${q.lemma}  ${q.gloss}',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                    color: okNow
                        ? const Color(0xFF14702E)
                        : AppDesignTokens.dangerText,
                  ),
                ),
              ),
            const SizedBox(height: 10),
            for (int i = 0; i < q.options.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _optionTile(i, q.options[i], q, answered),
              ),
          ],
        ),
      ),
    );
  }

  /// 题干只留第一条中文释义，去掉音标、词性和换行。
  String _promptOf(String gloss) {
    final String flat = gloss.replaceAll(r'\n', '\n').replaceAll('·', ' ');
    final int zh = flat.indexOf(RegExp(r'[\u4e00-\u9fa5]'));
    if (zh < 0) {
      return flat.replaceAll('\n', ' ').trim();
    }
    final String tail = flat.substring(zh);
    String out = tail.split(RegExp(r'[\n;；,，、]')).first.trim();
    out = out.replaceAll(RegExp(r'\s+'), '');
    if (out.length > 16) {
      out = '${out.substring(0, 16)}…';
    }
    return out.isEmpty ? '选出对应的英文' : out;
  }

  Widget _optionTile(
    int index,
    String option,
    BossQuizQuestion q,
    bool answered,
  ) {
    final bool isCorrect = option == q.correct;
    final bool isPicked = option == _picked;
    final bool reveal = answered && (isCorrect || isPicked);

    Color bg = AppDesignTokens.appWhite;
    Color border = AppDesignTokens.borderGray;
    Color fg = AppDesignTokens.textPrimary;
    if (reveal) {
      if (isCorrect) {
        bg = AppDesignTokens.successSoft;
        border = const Color(0xFF3FA85B);
        fg = const Color(0xFF14702E);
      } else {
        bg = AppDesignTokens.dangerSoft;
        border = AppDesignTokens.dangerText;
        fg = AppDesignTokens.dangerText;
      }
    }

    return AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border, width: reveal ? 2 : 1.2),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: answered ? null : () => unawaited(_pick(option)),
          child: SizedBox(
            height: 58,
            child: Row(
              children: <Widget>[
                const SizedBox(width: 12),
                Container(
                  width: 26,
                  height: 26,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: reveal && isCorrect
                        ? const Color(0xFF3FA85B)
                        : AppDesignTokens.softGray,
                  ),
                  child: Text(
                    String.fromCharCode(65 + index),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w900,
                      color: reveal && isCorrect
                          ? Colors.white
                          : AppDesignTokens.textSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    option,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: fg,
                    ),
                  ),
                ),
                if (isCorrect && answered)
                  const Icon(
                    Icons.check_circle_rounded,
                    size: 22,
                    color: Color(0xFF3FA85B),
                  )
                else if (isPicked && !isCorrect)
                  Icon(
                    Icons.cancel_rounded,
                    size: 22,
                    color: AppDesignTokens.dangerText,
                  ),
                const SizedBox(width: 12),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
