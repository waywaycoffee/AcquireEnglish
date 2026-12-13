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
  });
  final String text;
  final String source;
  final String materialId;
  final ExamErrorItem? mistake;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final words = companionWords(text);
    final saved = ref
        .watch(wordBookProvider)
        .where((e) => e.favorite)
        .map((e) => e.word)
        .toSet();
    final item = mistake;
    final inBook =
        item != null &&
        ref.watch(examErrorBookProvider).any((e) => e.id == item.id);
    void notify(String message) {
      Navigator.pop(context);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }

    void save(String target, {bool word = false}) {
      final book = ref.read(wordBookProvider.notifier);
      final ok = book.addFavoriteWord(
        rawWord: target,
        episodeId: 'companion:$materialId',
        course: '外教伴读',
        episode: source,
        time: '',
        lineKey: companionKey([materialId, text, target]),
        sentence: text,
        chinese: '',
        cardKind: word ? VocabCardKind.word : VocabCardKind.pattern,
      );
      if (!ok) {
        notify('收藏失败，请稍后重试');
        return;
      }
      book.enrollForReview(target);
      notify(word ? '已收藏 $target 并加入复习' : '已收藏到词书并加入复习');
    }

    // A correction card must teach the model answer, never the learner's error.
    final target = item == null
        ? (words.isEmpty ? source : text)
        : item.correctAnswer.isEmpty
        ? item.prompt
        : item.correctAnswer;
    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.all(20),
        children: [
          Text(source, style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 12),
          SelectableText(text),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: () => save(target),
            icon: const Icon(Icons.bookmark_add_outlined),
            label: Text(item == null ? '收藏整段讲解' : '收藏纠错记录'),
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
