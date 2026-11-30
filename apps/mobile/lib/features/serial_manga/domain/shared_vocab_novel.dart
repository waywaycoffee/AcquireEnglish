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
    this.title = '',
    this.errorMessage = '',
  });

  factory SharedNovelGenreItem.fromJson(Map<String, dynamic> json) {
    return SharedNovelGenreItem(
      genre: '${json['genre'] ?? ''}'.trim(),
      label: '${json['label'] ?? json['genre'] ?? ''}'.trim(),
      hook: '${json['hook'] ?? ''}'.trim(),
      status: '${json['status'] ?? 'missing'}'.trim(),
      ready: json['ready'] == true || '${json['status']}' == 'ready',
      novelId: ('${json['novel_id'] ?? ''}').trim().isEmpty
          ? null
          : '${json['novel_id']}'.trim(),
      chapterCount: (json['chapter_count'] as num?)?.toInt() ?? 0,
      title: '${json['title'] ?? ''}'.trim(),
      errorMessage: '${json['error_message'] ?? ''}'.trim(),
    );
  }

  final String genre;
  final String label;
  final String hook;
  final String status; // ready | generating | missing | failed
  final bool ready;
  final String? novelId;
  final int chapterCount;
  final String title;
  final String errorMessage;

  bool get isGenerating =>
      status == 'generating' || status == 'pending';

  bool get isMissing => status == 'missing' || status.isEmpty;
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
    return SharedNovelDetail(
      novelId: '${json['novel_id'] ?? ''}'.trim(),
      bookId: '${json['book_id'] ?? ''}'.trim(),
      genre: '${json['genre'] ?? ''}'.trim(),
      status: '${json['status'] ?? ''}'.trim(),
      ready: json['ready'] == true || '${json['status']}' == 'ready',
      title: '${json['title'] ?? ''}'.trim(),
      chapterCount: (json['chapter_count'] as num?)?.toInt() ?? chapters.length,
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
  final List<SharedNovelChapterSummary> chapters;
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
