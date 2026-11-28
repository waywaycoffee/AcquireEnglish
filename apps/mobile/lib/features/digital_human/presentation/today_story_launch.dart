import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../daily_path/domain/today_pickups.dart';
import '../../daily_review/presentation/daily_review_provider.dart';
import '../../phrases/presentation/phrase_book_provider.dart';
import '../../sync/data/acquire_api_client.dart';
import '../../words/presentation/word_book_provider.dart';
import '../data/today_learned_words.dart';
import 'digital_human_coach_screen.dart';

/// Opens the guided story lesson from today's words, chunks, and sentences.
Future<void> openTodayWordsStory({
  required BuildContext context,
  required WidgetRef ref,
  void Function(bool busy)? onBusy,
}) async {
  final ({List<String> chunks, List<String> sentences}) lines =
      todayStoryLines(phrases: ref.read(phraseBookProvider));
  final List<String> lemmas = todayLearnedLemmas(
    review: ref.read(dailyReviewProvider),
    favorites: ref.read(wordBookProvider),
  );
  if (lemmas.isEmpty && lines.chunks.isEmpty && lines.sentences.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('今天还没有新学的词、语块或句子')),
    );
    return;
  }
  onBusy?.call(true);
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    const SnackBar(content: Text('正在用今天学的内容生成故事…')),
  );
  try {
    final ({String title, String story, List<String> sentences})? story =
        await ref.read(acquireApiClientProvider).generateStoryFromWords(
              words: lemmas,
              chunks: lines.chunks,
              sentences: lines.sentences,
            );
    if (!context.mounted) return;
    if (story == null || story.sentences.isEmpty) {
      messenger.showSnackBar(
        const SnackBar(content: Text('故事生成失败，请先登录后重试')),
      );
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DigitalHumanCoachScreen(
          guidedLesson: true,
          lessonTitle: story.title,
          lessonText: story.sentences.join('\n'),
          practiceRole: 'learner',
        ),
      ),
    );
  } finally {
    onBusy?.call(false);
  }
}
