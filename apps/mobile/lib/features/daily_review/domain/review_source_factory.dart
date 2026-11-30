import '../../words/domain/vocab_card_kind.dart';
import '../../words/domain/word_review_settings.dart';
import '../../words/presentation/word_book_provider.dart';
import 'daily_review.dart';
import 'vocab_unified_queue.dart';

/// Build a [ReviewSource] for rich word-card UI (背词 / 复习 / 查词详情).
ReviewSource reviewSourceForWordCard(
  WordEntry word, {
  WordPracticeMode mode = WordPracticeMode.recognize,
  String? bookLabel,
}) {
  final WordOccurrence? occurrence = word.occurrences.firstOrNull;
  final WordContext? context = occurrence?.earliestContext;
  final String lineKey = context?.lineKey ?? '';
  final List<String> ms = lineKey.split('-');
  final int? startMs = ms.isNotEmpty ? int.tryParse(ms.first) : null;
  final int? endMs = ms.length > 1 ? int.tryParse(ms[1]) : null;
  final List<ReviewSourceLink> related = <ReviewSourceLink>[
  for (final WordOccurrence item in word.occurrences)
    if (item.episodeId.trim().isNotEmpty ||
        item.course.trim().isNotEmpty)
      ReviewSourceLink(
        label: '${item.course} · ${item.episode}',
        episodeId: item.episodeId,
        time: item.earliestContext?.time ?? item.time,
        english: item.earliestContext?.sentence ?? item.sentence,
        chinese: item.earliestContext?.chinese ?? item.chinese,
        mediaKind: item.mediaKind,
      ),
    if (bookLabel != null && bookLabel.trim().isNotEmpty)
      ReviewSourceLink(label: bookLabel, mediaKind: '书籍'),
  ];
  final String mediaKind = occurrence?.mediaKind ?? '';
  final String rawLabel = occurrence == null
      ? (bookLabel == null || bookLabel.isEmpty ? '收藏生词' : bookLabel)
      : '${occurrence.course} · ${occurrence.episode}';
  return ReviewSource(
    key: vocabFsrsKey(word.word, mode),
    kind: switch (word.kind) {
      VocabCardKind.word => ReviewKind.word,
      VocabCardKind.phrase => ReviewKind.phrase,
      VocabCardKind.pattern => ReviewKind.sentence,
    },
    question: word.word,
    answer: word.primaryGloss.isNotEmpty
        ? word.primaryGloss
        : ((word.definitionCn?.trim().isNotEmpty ?? false)
              ? word.definitionCn!
              : word.offlineDefinitionCn ?? ''),
    english: context?.sentence ?? occurrence?.sentence ?? word.sourceSentence ?? '',
    chinese:
        context?.apiTranslationCn ??
        context?.chinese ??
        occurrence?.chinese ??
        word.sourceSentenceCn ??
        '',
    sourceLabel: mediaKind.isEmpty || rawLabel == '收藏生词' || rawLabel == bookLabel
        ? (bookLabel != null && occurrence == null
              ? '收藏 · $rawLabel'
              : rawLabel)
        : '$mediaKind · $rawLabel',
    cardType: mode.name,
    relatedSources: related,
    episodeId: occurrence?.episodeId,
    time: context?.time ?? occurrence?.time,
    startMs: startMs,
    endMs: endMs,
    origin: word.favorite ? 'favorite' : 'studied',
    exampleEn: word.sourceSentence ?? '',
    exampleZh: word.sourceSentenceCn ?? '',
  );
}