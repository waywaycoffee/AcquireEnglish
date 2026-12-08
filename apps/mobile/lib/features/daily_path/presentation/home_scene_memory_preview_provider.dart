import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../daily_review/domain/daily_review.dart';
import '../../daily_review/presentation/daily_review_provider.dart';
import '../../phrases/presentation/phrase_book_provider.dart';
import '../../words/domain/scene_memory_rules.dart';
import '../../words/presentation/word_book_provider.dart';

/// Compact preview row for home「今日复习」scene-memory cards.
class HomeSceneMemoryPreviewItem {
  const HomeSceneMemoryPreviewItem({
    required this.title,
    required this.translation,
    required this.kind,
    required this.scene,
    required this.source,
    required this.sentence,
    required this.sentenceCn,
    required this.phonetic,
    required this.dueToday,
    required this.encounterTimes,
    required this.sceneCount,
    this.word,
    this.collectedAtMs,
  });

  final String title;
  final String translation;
  final String kind;
  final String scene;
  final String source;
  final String sentence;
  final String sentenceCn;
  final String phonetic;
  final bool dueToday;
  final int encounterTimes;
  final int sceneCount;
  final String? word;
  final int? collectedAtMs;
}

class HomeSceneMemoryPreview {
  const HomeSceneMemoryPreview({
    required this.activeCount,
    required this.dueCount,
    required this.items,
  });

  final int activeCount;
  final int dueCount;
  final List<HomeSceneMemoryPreviewItem> items;
}

String _kindLabel(VocabCardKind kind) => switch (kind) {
      VocabCardKind.word => '单词',
      VocabCardKind.phrase => '短语',
      VocabCardKind.pattern => '句子',
    };

String _phraseScene(PhraseEntry phrase) {
  final String id = phrase.episodeId ?? '';
  if (id.startsWith('scene:') ||
      id.startsWith('photo_tutor:') ||
      phrase.course == '数字人识物' ||
      phrase.course == '拍照识词') {
    return '拍照';
  }
  if (id.startsWith('reading:') || phrase.course.startsWith('阅读')) {
    return '阅读';
  }
  if (id.isNotEmpty) return '视频';
  return '其他';
}

/// Due-first scene-memory preview for the home review card.
final Provider<HomeSceneMemoryPreview> homeSceneMemoryPreviewProvider =
    Provider<HomeSceneMemoryPreview>((Ref ref) {
  final List<WordEntry> favorites = ref.watch(wordBookProvider);
  final List<PhraseEntry> phrases = ref.watch(phraseBookProvider);
  final List<HomeSceneMemoryPreviewItem> due = <HomeSceneMemoryPreviewItem>[];
  final List<HomeSceneMemoryPreviewItem> rest = <HomeSceneMemoryPreviewItem>[];
  int active = 0;

  for (final WordEntry word in favorites) {
    if (!word.favorite || !hasRealSceneEncounter(word)) continue;
    if (isSceneMemoryLearned(word)) continue;
    active += 1;
    final WordOccurrence? source =
        word.occurrences.where(isRealSceneOccurrence).firstOrNull;
    final String scene = sceneMemorySourceKind(source);
    final bool isDue = isSceneMemoryDue(word);
    final String sourceLabel = source == null
        ? ''
        : '${source.course} · ${source.episode}'
            '${source.time.trim().isEmpty ? '' : '  ·  ${source.time}'}';
    final String sentence =
        source?.earliestContext?.sentence ?? source?.sentence ?? '';
    final String sentenceCn =
        source?.earliestContext?.chinese ?? source?.chinese ?? '';
    final HomeSceneMemoryPreviewItem item = HomeSceneMemoryPreviewItem(
      title: word.word,
      translation: word.primaryGloss,
      kind: _kindLabel(word.kind),
      scene: scene,
      source: sourceLabel,
      sentence: sentence.trim().isNotEmpty ? sentence.trim() : word.sourceSentence,
      sentenceCn:
          sentenceCn.trim().isNotEmpty ? sentenceCn.trim() : word.sourceSentenceCn,
      phonetic: (word.phonetic ?? '').trim(),
      dueToday: isDue,
      encounterTimes: realEncounterTimes(word),
      sceneCount: realSceneCount(word),
      word: word.word,
      collectedAtMs: word.collectedAtMs,
    );
    if (isDue) {
      due.add(item);
    } else {
      rest.add(item);
    }
  }

  for (final PhraseEntry phrase in phrases) {
    if (phrase.archived) continue;
    final String? episodeId = phrase.episodeId?.trim();
    if (episodeId == null ||
        episodeId.isEmpty ||
        episodeId == kRemoteCloudEpisodeId) {
      continue;
    }
    active += 1;
    final String kind =
        reviewKindForPhraseEntry(phrase) == ReviewKind.sentence ? '句子' : '短语';
    rest.add(
      HomeSceneMemoryPreviewItem(
        title: phrase.english,
        translation: phrase.chinese,
        kind: kind,
        scene: _phraseScene(phrase),
        source: <String>[phrase.course, phrase.episode]
            .where((String name) => name.isNotEmpty)
            .join(' · '),
        sentence: phrase.english,
        sentenceCn: phrase.chinese,
        phonetic: '',
        dueToday: false,
        encounterTimes: 1,
        sceneCount: 1,
        word: null,
        collectedAtMs: DateTime.tryParse(phrase.collectedAt ?? '')
            ?.millisecondsSinceEpoch,
      ),
    );
  }

  final List<HomeSceneMemoryPreviewItem> preview = <HomeSceneMemoryPreviewItem>[
    ...due,
    ...rest,
  ].take(3).toList(growable: false);

  return HomeSceneMemoryPreview(
    activeCount: active,
    dueCount: due.length,
    items: preview,
  );
});
