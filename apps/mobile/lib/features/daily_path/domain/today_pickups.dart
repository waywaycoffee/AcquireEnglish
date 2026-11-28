import '../../daily_review/domain/daily_review.dart';
import '../../phrases/presentation/phrase_book_provider.dart';
import '../../words/presentation/word_book_provider.dart';

enum TodayPickupKind { video, reading, photo, chunk }

/// One row under 今天收回来. Due counts stay on the FSRS queue.
class TodayPickup {
  const TodayPickup({
    required this.kind,
    required this.title,
    this.wordCount = 0,
    this.lineCount = 0,
    this.episodeId = '',
    this.startTime = '',
    this.docId = '',
    this.teachLines = const <String>[],
  });

  final TodayPickupKind kind;
  final String title;
  final int wordCount;
  final int lineCount;
  final String episodeId;
  final String startTime;
  final String docId;
  final List<String> teachLines;

  String get detail {
    switch (kind) {
      case TodayPickupKind.video:
        final List<String> parts = <String>[
          if (lineCount > 0) '$lineCount 句',
          if (wordCount > 0) '$wordCount 个词',
        ];
        final String body = parts.isEmpty ? '今天看过' : parts.join(' · ');
        return title.isEmpty ? body : '$title · $body';
      case TodayPickupKind.reading:
        final String where = title.isEmpty ? '阅读' : title;
        return '$where · $wordCount 个生词';
      case TodayPickupKind.photo:
        return '今天 $wordCount 个物品词';
      case TodayPickupKind.chunk:
        if (teachLines.isEmpty) return '$wordCount 个语块';
        return teachLines.take(2).join(' · ');
    }
  }
}

List<TodayPickup> todayPickups({
  required List<WordEntry> words,
  required List<PhraseEntry> phrases,
  DateTime? now,
}) {
  final String day = reviewDayKey(now ?? DateTime.now());
  final List<WordEntry> fresh = words
      .where((WordEntry word) => _wordCollectedToday(word, day))
      .toList(growable: false);
  final List<PhraseEntry> freshPhrases = phrases
      .where((PhraseEntry phrase) => _phraseCollectedToday(phrase, day))
      .toList(growable: false);

  final List<_Hit> video = <_Hit>[];
  final List<_Hit> reading = <_Hit>[];
  final List<_Hit> photo = <_Hit>[];
  final List<String> chunks = <String>[];
  final List<PhraseEntry> videoLines = <PhraseEntry>[];

  for (final WordEntry word in fresh) {
    final WordOccurrence? occurrence = _primaryOccurrence(word);
    if (occurrence == null) continue;
    final String kind = occurrence.mediaKind;
    final _Hit hit = _Hit(word: word, occurrence: occurrence);
    if (kind == '拍照') {
      photo.add(hit);
    } else if (kind == '文章' || kind == '书籍') {
      reading.add(hit);
    } else if (kind == '视频') {
      video.add(hit);
    }
  }

  for (final PhraseEntry phrase in freshPhrases) {
    final String english = phrase.english.trim();
    if (english.isEmpty) continue;
    final int wordsInLine = english
        .split(RegExp(r'\s+'))
        .where((String part) => part.isNotEmpty)
        .length;
    if (wordsInLine <= 6) {
      chunks.add(english);
    } else {
      videoLines.add(phrase);
    }
  }

  final List<TodayPickup> rows = <TodayPickup>[];
  if (video.isNotEmpty || videoLines.isNotEmpty) {
    final _Hit? sample = video.isEmpty ? null : video.first;
    final PhraseEntry? line = videoLines.isEmpty ? null : videoLines.first;
    final WordContext? scene = sample?.occurrence.earliestContext;
    rows.add(
      TodayPickup(
        kind: TodayPickupKind.video,
        title: _headline(
          sample == null
              ? '${line?.course ?? ''} ${line?.episode ?? ''}'
              : '${sample.occurrence.course} ${sample.occurrence.episode}',
        ),
        wordCount: video.length,
        lineCount: videoLines.length,
        episodeId: (line?.episodeId ?? sample?.occurrence.episodeId ?? '')
            .trim(),
        startTime: (line?.startTime ?? line?.time ?? scene?.time ?? '').trim(),
      ),
    );
  }
  if (reading.isNotEmpty) {
    final _Hit sample = reading.first;
    final String episodeId = sample.occurrence.episodeId.trim();
    final String docId = episodeId.startsWith('reading:')
        ? episodeId.substring('reading:'.length).trim()
        : '';
    rows.add(
      TodayPickup(
        kind: TodayPickupKind.reading,
        title: _headline(
          '${sample.occurrence.course} ${sample.occurrence.episode}',
        ),
        wordCount: reading.length,
        docId: docId,
      ),
    );
  }
  if (photo.isNotEmpty) {
    rows.add(
      TodayPickup(
        kind: TodayPickupKind.photo,
        title: '拍照',
        wordCount: photo.length,
        teachLines: photo
            .map((_Hit hit) {
              final String gloss = hit.word.primaryGloss.trim();
              return gloss.isEmpty
                  ? hit.word.word.trim()
                  : '${hit.word.word.trim()} — $gloss';
            })
            .where((String line) => line.isNotEmpty)
            .toList(growable: false),
      ),
    );
  }
  if (chunks.isNotEmpty) {
    rows.add(
      TodayPickup(
        kind: TodayPickupKind.chunk,
        title: '语块',
        wordCount: chunks.length,
        teachLines: chunks,
      ),
    );
  }
  return rows;
}

/// Chunks and full sentences collected today, for the story prompt.
({List<String> chunks, List<String> sentences}) todayStoryLines({
  required List<PhraseEntry> phrases,
  DateTime? now,
}) {
  final String day = reviewDayKey(now ?? DateTime.now());
  final List<String> chunks = <String>[];
  final List<String> sentences = <String>[];
  for (final PhraseEntry phrase in phrases) {
    if (!_phraseCollectedToday(phrase, day)) continue;
    final String english = phrase.english.trim();
    if (english.isEmpty) continue;
    final int wordsInLine = english
        .split(RegExp(r'\s+'))
        .where((String part) => part.isNotEmpty)
        .length;
    if (wordsInLine <= 6) {
      chunks.add(english);
    } else {
      sentences.add(english);
    }
  }
  return (
    chunks: chunks.take(8).toList(growable: false),
    sentences: sentences.take(6).toList(growable: false),
  );
}

bool _wordCollectedToday(WordEntry word, String day) {
  if (!word.favorite) return false;
  final int? ms = word.collectedAtMs;
  if (ms == null) return false;
  return reviewDayKey(DateTime.fromMillisecondsSinceEpoch(ms)) == day;
}

bool _phraseCollectedToday(PhraseEntry phrase, String day) {
  if (phrase.archived) return false;
  final DateTime? collected = DateTime.tryParse(phrase.collectedAt ?? '');
  if (collected == null) return false;
  return reviewDayKey(collected.toLocal()) == day;
}

WordOccurrence? _primaryOccurrence(WordEntry word) {
  for (final WordOccurrence occurrence in word.occurrences) {
    if (occurrence.mediaKind == '拍照') return occurrence;
  }
  for (final WordOccurrence occurrence in word.occurrences) {
    if (occurrence.mediaKind == '文章' || occurrence.mediaKind == '书籍') {
      return occurrence;
    }
  }
  for (final WordOccurrence occurrence in word.occurrences) {
    if (occurrence.mediaKind == '视频') return occurrence;
  }
  return null;
}

String _headline(String raw) {
  return raw.replaceAll(RegExp(r'\s+'), ' ').trim();
}

class _Hit {
  const _Hit({required this.word, required this.occurrence});
  final WordEntry word;
  final WordOccurrence occurrence;
}
