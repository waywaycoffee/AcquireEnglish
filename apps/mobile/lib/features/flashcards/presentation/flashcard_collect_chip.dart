import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../vocab/presentation/vocab_theme.dart';
import '../flashcards_providers.dart';

/// 各模块通用的「收进闪卡」小按钮：只入收藏池，不立刻成卡。
///
/// 成卡入口统一放在背单词模块 `/words/flashcards`。
class FlashcardCollectChip extends ConsumerStatefulWidget {
  const FlashcardCollectChip({
    super.key,
    required this.lemma,
    this.pos = '',
    this.ipa = '',
    this.gloss = '',
    this.module = 'vocab',
    this.refId = '',
  });

  final String lemma;
  final String pos;
  final String ipa;
  final String gloss;

  /// vocab / video / reading / grammar
  final String module;
  final String refId;

  @override
  ConsumerState<FlashcardCollectChip> createState() =>
      _FlashcardCollectChipState();
}

class _FlashcardCollectChipState extends ConsumerState<FlashcardCollectChip> {
  bool _busy = false;
  bool _done = false;

  Future<void> _collect() async {
    if (_busy || _done) return;
    setState(() => _busy = true);
    final bool ok = await ref
        .read(flashcardPoolProvider.notifier)
        .collect(
          lemma: widget.lemma,
          pos: widget.pos,
          ipa: widget.ipa,
          gloss: widget.gloss,
          module: widget.module,
          refId: widget.refId,
        );
    if (!mounted) return;
    setState(() {
      _busy = false;
      _done = ok;
    });
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(ok ? '已收进闪卡池，去「背单词 · 单词闪卡」里成卡' : '收藏失败，请检查网络后重试'),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final Color tone = _done ? VocabTheme.mastered : VocabTheme.accent;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: _collect,
        child: Container(
          padding: const EdgeInsets.fromLTRB(10, 6, 12, 6),
          decoration: BoxDecoration(
            color: tone.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: tone.withValues(alpha: 0.35)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (_busy)
                SizedBox(
                  width: 13,
                  height: 13,
                  child: CircularProgressIndicator(strokeWidth: 1.6, color: tone),
                )
              else
                Icon(
                  _done ? Icons.bookmark_added : Icons.bookmark_add_outlined,
                  size: 15,
                  color: tone,
                ),
              const SizedBox(width: 5),
              Text(
                _done ? '已收进闪卡' : '收进闪卡',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: tone,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
