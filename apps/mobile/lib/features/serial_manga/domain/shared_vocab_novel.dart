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
    this.storySynopsis = '',
    this.vocabList = const <({String word, String meaning})>[],
    this.targetWords = const <({String word, String meaning})>[],
  });

  factory SharedNovelChapterContent.fromJson(Map<String, dynamic> json) {
    List<({String word, String meaning})> parseVocab(Object? raw) {
      final List<({String word, String meaning})> out =
          <({String word, String meaning})>[];
      if (raw is! List) return out;
      for (final Object? row in raw) {
        if (row is! Map) continue;
        final String word = '${row['word'] ?? ''}'.trim().toLowerCase();
        final String meaning = '${row['meaning'] ?? row['gloss'] ?? ''}'.trim();
        if (word.isEmpty) continue;
        out.add((word: word, meaning: meaning));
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
  final String storySynopsis;
  final String content;
  final List<({String word, String meaning})> vocabList;
  final List<({String word, String meaning})> targetWords;

  String meaningFor(String word) {
    final String key = word.trim().toLowerCase();
    for (final ({String word, String meaning}) v in vocabList) {
      if (v.word == key) return v.meaning;
    }
    for (final ({String word, String meaning}) v in targetWords) {
      if (v.word == key) return v.meaning;
    }
    return '';
  }
}
