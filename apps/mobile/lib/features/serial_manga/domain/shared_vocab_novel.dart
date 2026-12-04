/// Shared vocab novel catalog row (book × genre, all users).
class SharedNovelGenreItem {
  const SharedNovelGenreItem({
    required this.genre,
    required this.label,
    required this.hook,
    required this.status,
    required this.ready,
    this.novelId,
    this.chapterCount = 0,
    this.plannedChapters = 0,
    this.title = '',
    this.errorMessage = '',
    this.readable = false,
  });

  factory SharedNovelGenreItem.fromJson(Map<String, dynamic> json) {
    final int chapterCount = (json['chapter_count'] as num?)?.toInt() ?? 0;
    return SharedNovelGenreItem(
      genre: '${json['genre'] ?? ''}'.trim(),
      label: '${json['label'] ?? json['genre'] ?? ''}'.trim(),
      hook: '${json['hook'] ?? ''}'.trim(),
      status: '${json['status'] ?? 'missing'}'.trim(),
      ready: json['ready'] == true || '${json['status']}' == 'ready',
      novelId: ('${json['novel_id'] ?? ''}').trim().isEmpty
          ? null
          : '${json['novel_id']}'.trim(),
      chapterCount: chapterCount,
      plannedChapters: (json['planned_chapters'] as num?)?.toInt() ??
          (json['target_chapters'] as num?)?.toInt() ??
          0,
      title: '${json['title'] ?? ''}'.trim(),
      errorMessage: '${json['error_message'] ?? ''}'.trim(),
      readable: json['readable'] == true || chapterCount > 0,
    );
  }

  final String genre;
  final String label;
  final String hook;
  final String status; // ready | generating | missing | failed
  final bool ready;
  final String? novelId;
  final int chapterCount;
  final int plannedChapters;
  final String title;
  final String errorMessage;
  final bool readable;

  bool get isGenerating =>
      status == 'generating' || status == 'pending';

  bool get isMissing => status == 'missing' || status.isEmpty;

  bool get canRead => readable || ready || chapterCount > 0;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'genre': genre,
        'label': label,
        'hook': hook,
        'status': status,
        'ready': ready,
        'novel_id': novelId,
        'chapter_count': chapterCount,
        'planned_chapters': plannedChapters,
        'title': title,
        'error_message': errorMessage,
        'readable': readable,
      };
}

class SharedNovelChapterSummary {
  const SharedNovelChapterSummary({
    required this.chapterNum,
    required this.chapterTitle,
    this.highlight = '',
  });

  factory SharedNovelChapterSummary.fromJson(Map<String, dynamic> json) {
    return SharedNovelChapterSummary(
      chapterNum: (json['chapter_num'] as num?)?.toInt() ?? 1,
      chapterTitle: '${json['chapter_title'] ?? ''}'.trim(),
      highlight: '${json['highlight'] ?? ''}'.trim(),
    );
  }

  final int chapterNum;
  final String chapterTitle;
  final String highlight;
}

class SharedNovelDetail {
  const SharedNovelDetail({
    required this.novelId,
    required this.bookId,
    required this.genre,
    required this.status,
    required this.ready,
    required this.title,
    required this.chapters,
    this.chapterCount = 0,
    this.plannedChapters = 0,
  });

  factory SharedNovelDetail.fromJson(Map<String, dynamic> json) {
    final List<SharedNovelChapterSummary> chapters =
        <SharedNovelChapterSummary>[];
    final Object? raw = json['chapters'];
    if (raw is List) {
      for (final Object? row in raw) {
        if (row is Map) {
          chapters.add(
            SharedNovelChapterSummary.fromJson(Map<String, dynamic>.from(row)),
          );
        }
      }
    }
    final int chapterCount =
        (json['chapter_count'] as num?)?.toInt() ?? chapters.length;
    return SharedNovelDetail(
      novelId: '${json['novel_id'] ?? ''}'.trim(),
      bookId: '${json['book_id'] ?? ''}'.trim(),
      genre: '${json['genre'] ?? ''}'.trim(),
      status: '${json['status'] ?? ''}'.trim(),
      ready: json['ready'] == true || '${json['status']}' == 'ready',
      title: '${json['title'] ?? ''}'.trim(),
      chapterCount: chapterCount,
      plannedChapters: (json['planned_chapters'] as num?)?.toInt() ??
          (json['target_chapters'] as num?)?.toInt() ??
          0,
      chapters: chapters,
    );
  }

  final String novelId;
  final String bookId;
  final String genre;
  final String status;
  final bool ready;
  final String title;
  final int chapterCount;
  final int plannedChapters;
  final List<SharedNovelChapterSummary> chapters;

  bool get isGenerating =>
      status == 'generating' || status == 'pending';

  bool get canRead => ready || chapters.isNotEmpty || chapterCount > 0;
}

class SharedNovelChapterContent {
  const SharedNovelChapterContent({
    required this.novelId,
    required this.bookId,
    required this.genre,
    required this.chapterNum,
    required this.chapterTitle,
    required this.content,
    this.storyTitle = '',
    this.highlight = '',
    this.cliffhanger = '',
    this.storySynopsis = '',
    this.vocabList = const <SharedNovelVocabItem>[],
    this.targetWords = const <SharedNovelVocabItem>[],
  });

  factory SharedNovelChapterContent.fromJson(Map<String, dynamic> json) {
    List<SharedNovelVocabItem> parseVocab(Object? raw) {
      final List<SharedNovelVocabItem> out = <SharedNovelVocabItem>[];
      if (raw is! List) return out;
      for (final Object? row in raw) {
        if (row is! Map) continue;
        final SharedNovelVocabItem? item =
            SharedNovelVocabItem.tryParse(Map<String, dynamic>.from(row));
        if (item != null) out.add(item);
      }
      return out;
    }

    return SharedNovelChapterContent(
      novelId: '${json['novel_id'] ?? ''}'.trim(),
      bookId: '${json['book_id'] ?? ''}'.trim(),
      genre: '${json['genre'] ?? ''}'.trim(),
      storyTitle: '${json['story_title'] ?? ''}'.trim(),
      chapterNum: (json['chapter_num'] as num?)?.toInt() ?? 1,
      chapterTitle: '${json['chapter_title'] ?? ''}'.trim(),
      highlight: '${json['highlight'] ?? ''}'.trim(),
      cliffhanger: '${json['cliffhanger'] ?? ''}'.trim(),
      storySynopsis: '${json['story_synopsis'] ?? ''}'.trim(),
      content: '${json['content'] ?? ''}'.trim(),
      vocabList: parseVocab(json['vocab_list']),
      targetWords: parseVocab(json['target_words']),
    );
  }

  final String novelId;
  final String bookId;
  final String genre;
  final String storyTitle;
  final int chapterNum;
  final String chapterTitle;
  final String highlight;
  final String cliffhanger;
  final String storySynopsis;
  final String content;
  final List<SharedNovelVocabItem> vocabList;
  final List<SharedNovelVocabItem> targetWords;

  String meaningFor(String word) {
    final String key = word.trim().toLowerCase();
    for (final SharedNovelVocabItem v in vocabList) {
      if (v.word == key) return v.meaning;
    }
    for (final SharedNovelVocabItem v in targetWords) {
      if (v.word == key) return v.meaning;
    }
    return '';
  }

  /// Lemmas used for body highlighting (Format B: no inline gloss).
  Set<String> get highlightLemmas {
    final Set<String> out = <String>{};
    for (final SharedNovelVocabItem v in vocabList) {
      if (v.word.isNotEmpty) out.add(v.word);
    }
    for (final SharedNovelVocabItem v in targetWords) {
      if (v.word.isNotEmpty) out.add(v.word);
    }
    return out;
  }
}

class SharedNovelVocabItem {
  const SharedNovelVocabItem({
    required this.word,
    this.meaning = '',
    this.pos = '',
    this.chapterCount = 1,
    this.exposureCount = 1,
  });

  static SharedNovelVocabItem? tryParse(Map<String, dynamic> json) {
    final String word = '${json['word'] ?? ''}'.trim().toLowerCase();
    if (word.isEmpty) return null;
    return SharedNovelVocabItem(
      word: word,
      meaning: '${json['meaning'] ?? json['gloss'] ?? ''}'.trim(),
      pos: '${json['pos'] ?? ''}'.trim(),
      chapterCount: (json['chapter_count'] as num?)?.toInt() ?? 1,
      exposureCount: (json['exposure_count'] as num?)?.toInt() ?? 1,
    );
  }

  final String word;
  final String meaning;
  final String pos;
  final int chapterCount;
  final int exposureCount;
}

/// One inline hit of a lemma inside a shared vocab novel.
class SharedNovelLemmaOccurrence {
  const SharedNovelLemmaOccurrence({
    required this.chapterNum,
    required this.chapterTitle,
    required this.offset,
    required this.snippet,
    this.endOffset = 0,
    this.matched = '',
  });

  factory SharedNovelLemmaOccurrence.fromJson(Map<String, dynamic> json) {
    return SharedNovelLemmaOccurrence(
      chapterNum: (json['chapter_num'] as num?)?.toInt() ?? 1,
      chapterTitle: '${json['chapter_title'] ?? ''}'.trim(),
      offset: (json['offset'] as num?)?.toInt() ?? 0,
      endOffset: (json['end_offset'] as num?)?.toInt() ?? 0,
      snippet: '${json['snippet'] ?? ''}'.trim(),
      matched: '${json['matched'] ?? ''}'.trim(),
    );
  }

  final int chapterNum;
  final String chapterTitle;
  final int offset;
  final int endOffset;
  final String snippet;
  final String matched;
}

/// Word-card payload: counts + jumpable locations across the novel.
class SharedNovelLemmaIndex {
  const SharedNovelLemmaIndex({
    required this.word,
    required this.occurrences,
    this.meaning = '',
    this.pos = '',
    this.occurrenceCount = 0,
    this.chapterCount = 0,
    this.exposureCount = 0,
    this.storyTitle = '',
  });

  factory SharedNovelLemmaIndex.fromJson(Map<String, dynamic> json) {
    final List<SharedNovelLemmaOccurrence> hits =
        <SharedNovelLemmaOccurrence>[];
    final Object? raw = json['occurrences'];
    if (raw is List) {
      for (final Object? row in raw) {
        if (row is Map) {
          hits.add(
            SharedNovelLemmaOccurrence.fromJson(
              Map<String, dynamic>.from(row),
            ),
          );
        }
      }
    }
    final int occurrenceCount =
        (json['occurrence_count'] as num?)?.toInt() ?? hits.length;
    return SharedNovelLemmaIndex(
      word: '${json['word'] ?? ''}'.trim().toLowerCase(),
      meaning: '${json['meaning'] ?? ''}'.trim(),
      pos: '${json['pos'] ?? ''}'.trim(),
      occurrenceCount: occurrenceCount,
      chapterCount: (json['chapter_count'] as num?)?.toInt() ?? 0,
      exposureCount: (json['exposure_count'] as num?)?.toInt() ??
          occurrenceCount,
      storyTitle: '${json['story_title'] ?? ''}'.trim(),
      occurrences: hits,
    );
  }

  final String word;
  final String meaning;
  final String pos;
  final int occurrenceCount;
  final int chapterCount;
  final int exposureCount;
  final String storyTitle;
  final List<SharedNovelLemmaOccurrence> occurrences;
}
