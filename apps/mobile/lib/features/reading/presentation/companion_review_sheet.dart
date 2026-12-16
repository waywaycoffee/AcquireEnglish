import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../exam/data/exam_error_book_store.dart';
import '../../words/domain/vocab_card_kind.dart';
import '../../words/presentation/word_book_provider.dart';
import '../domain/companion_review.dart';

class CompanionReviewSheet extends ConsumerWidget {
  const CompanionReviewSheet({
    super.key,
    required this.text,
    required this.source,
    required this.materialId,
    this.mistake,
    this.natural,
  });
  final String text;
  final String source;
  final String materialId;
  final ExamErrorItem? mistake;
  final String? natural;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final item = mistake;
    final model = item?.correctAnswer.trim() ?? '';
    final contextLine = model.isEmpty ? item?.prompt ?? text : model;
    final words = companionWords(contextLine);
    final saved = ref
        .watch(wordBookProvider)
        .where((e) => e.favorite)
        .map((e) => e.word)
        .toSet();
    final inBook =
        item != null &&
        ref.watch(examErrorBookProvider).any((e) => e.id == item.id);
    void notify(String message) {
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(message),
          behavior: SnackBarBehavior.floating,
          // Keep the composer and the microphone accessible after saving.
          margin: const EdgeInsets.fromLTRB(12, 4, 12, 86),
          duration: const Duration(seconds: 2),
        ),
      );
    }

    Future<void> save(String target, {bool word = false}) async {
      final book = ref.read(wordBookProvider.notifier);
      final String details = item == null || word
          ? ''
          : [
              '原句：${item.wrongAnswer}',
              if (item.note.isNotEmpty) item.note,
            ].join('\n');
      final ok = book.addFavoriteWord(
        rawWord: target,
        episodeId: 'companion:$materialId',
        course: item != null && !word ? '外教纠错' : '外教伴读',
        episode: source,
        time: '',
        lineKey: companionKey([materialId, text, target]),
        sentence: word ? contextLine : target,
        chinese: details,
        cardKind: word ? VocabCardKind.word : VocabCardKind.pattern,
      );
      if (!ok || !book.enrollForReview(target)) {
        notify('收藏失败，请稍后重试');
        return;
      }
      if (inBook && !word) {
        await ref.read(examErrorBookProvider.notifier).markFsrs(item.id);
      }
      if (context.mounted)
        notify(word ? '已收藏 $target 并加入 FSRS 复习' : '已收藏到词书并加入 FSRS 复习');
    }

    // A correction card must teach the model answer, never the learner's error.
    final target = contextLine;
    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.all(20),
        children: [
          Text(source, style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 12),
          SelectableText(text),
          if (item != null && text == item.wrongAnswer) ...[
            const SizedBox(height: 10),
            if (item.note.isNotEmpty) Text(item.note),
            if (model.isNotEmpty)
              Text(model, style: Theme.of(context).textTheme.titleMedium),
          ],
          const SizedBox(height: 16),
          if (item != null && model.isEmpty)
            const Text('还没有示范答案，可以先加入错题本，或收藏题目中的单词。')
          else ...[
            const Text('收藏后加入 FSRS 间隔复习'),
            FilledButton.icon(
              onPressed: words.isEmpty ? null : () => save(target),
              icon: const Icon(Icons.bookmark_add_outlined),
              label: Text(item == null ? '收藏整段讲解' : '收藏纠错记录'),
            ),
          ],
          if (natural != null && natural!.isNotEmpty && natural != target)
            OutlinedButton.icon(
              onPressed: () => save(natural!),
              icon: const Icon(Icons.chat_bubble_outline_rounded),
              label: const Text('收藏地道说法'),
            ),
          if (item != null)
            OutlinedButton.icon(
              onPressed: inBook
                  ? null
                  : () async {
                      try {
                        await ref
                            .read(examErrorBookProvider.notifier)
                            .add(item);
                        if (context.mounted) notify('已加入错题本');
                      } catch (_) {
                        if (context.mounted) notify('保存失败，请重试');
                      }
                    },
              icon: const Icon(Icons.menu_book_outlined),
              label: Text(inBook ? '已加入错题本' : '加入错题本'),
            ),
          if (words.isNotEmpty) ...[
            const Divider(height: 32),
            const Text('点选单词收藏'),
            Wrap(
              spacing: 8,
              children: [
                for (final word in words)
                  ActionChip(
                    label: Text(word),
                    avatar: saved.contains(normalizeLexeme(word))
                        ? const Icon(Icons.check, size: 16)
                        : null,
                    onPressed: saved.contains(normalizeLexeme(word))
                        ? null
                        : () => save(word, word: true),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
