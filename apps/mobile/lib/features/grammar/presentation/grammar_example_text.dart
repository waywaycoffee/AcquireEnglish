import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/presentation/word_lookup_popup.dart';

/// 语法例句：按单词切开、每个词可点，点开词典弹窗。
/// 弹窗里自带「收进词袋」，所以语法模块也有了收藏入口；
/// 收藏的仍是单词/短语，不包括整句，与交叉模块收藏的口径一致。
class GrammarExampleText extends ConsumerStatefulWidget {
  const GrammarExampleText({
    required this.sentenceEn,
    required this.nodeId,
    this.style,
    this.hint = false,
    super.key,
  });

  final String sentenceEn;
  final String nodeId;
  final TextStyle? style;

  /// 是否在句下补一行「点词可收词」提示。
  final bool hint;

  @override
  ConsumerState<GrammarExampleText> createState() => _GrammarExampleTextState();
}

class _GrammarExampleTextState extends ConsumerState<GrammarExampleText> {
  /// 词 / 非词（空格、标点）交替，保留原句的排版与标点。
  static final RegExp _token = RegExp(r"[A-Za-z][A-Za-z''\-]*|[^A-Za-z]+");

  List<TapGestureRecognizer> _recognizers = <TapGestureRecognizer>[];
  List<InlineSpan> _spans = <InlineSpan>[];

  @override
  void initState() {
    super.initState();
    _buildSpans();
  }

  @override
  void didUpdateWidget(covariant GrammarExampleText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sentenceEn != widget.sentenceEn) _buildSpans();
  }

  @override
  void dispose() {
    for (final TapGestureRecognizer r in _recognizers) {
      r.dispose();
    }
    _recognizers = <TapGestureRecognizer>[];
    super.dispose();
  }

  void _buildSpans() {
    for (final TapGestureRecognizer r in _recognizers) {
      r.dispose();
    }
    _recognizers = <TapGestureRecognizer>[];
    final List<InlineSpan> spans = <InlineSpan>[];
    for (final RegExpMatch m in _token.allMatches(widget.sentenceEn)) {
      final String chunk = m.group(0) ?? '';
      if (chunk.isEmpty) continue;
      final bool isWord = RegExp('[A-Za-z]').hasMatch(chunk[0]);
      if (!isWord || chunk.length < 2) {
        spans.add(TextSpan(text: chunk));
        continue;
      }
      final TapGestureRecognizer rec = TapGestureRecognizer()
        ..onTap = () => _openLookup(chunk);
      _recognizers.add(rec);
      spans.add(
        TextSpan(
          text: chunk,
          recognizer: rec,
          style: const TextStyle(
            decoration: TextDecoration.underline,
            decorationStyle: TextDecorationStyle.dotted,
          ),
        ),
      );
    }
    _spans = spans;
  }

  Future<void> _openLookup(String word) async {
    final String sentence = widget.sentenceEn;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (BuildContext ctx) {
        final double maxH = MediaQuery.sizeOf(ctx).height * 0.62;
        return SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              12,
              0,
              12,
              MediaQuery.paddingOf(ctx).bottom + 12,
            ),
            child: WordLookupPopupCard(
              rawWord: word,
              contextSentence: sentence,
              flashcardModule: 'grammar',
              flashcardRefId: widget.nodeId,
              maxHeight: maxH,
              onClose: () => Navigator.pop(ctx),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final Widget sentence = Text.rich(
      TextSpan(children: _spans),
      style: widget.style,
    );
    if (!widget.hint) return sentence;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        sentence,
        const SizedBox(height: 6),
        Text(
          '点句中单词可查词，并收进单词闪卡的词袋',
          style: TextStyle(
            color: widget.style?.color?.withValues(alpha: 0.6),
            fontSize: 11,
          ),
        ),
      ],
    );
  }
}
