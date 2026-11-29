/// Cloud-generated 词书固定单词连载漫剧 chapter (ECS DeepSeek + SQLite snapshot).
class SerialMangaChapter {
  const SerialMangaChapter({
    required this.chapterId,
    required this.storyId,
    required this.bookId,
    required this.chapterNum,
    required this.assignDate,
    required this.chapterTitle,
    required this.storyTitle,
    required this.content,
    required this.targetWords,
    this.storySynopsis = '',
    this.enScript = '',
    this.vocabList = const <SerialMangaVocab>[],
    this.level = 'zhongkao',
    this.cached = false,
    this.validationPassed = true,
    this.attempts = 1,
  });

  factory SerialMangaChapter.fromJson(Map<String, dynamic> json) {
    final List<SerialMangaVocab> targets = <SerialMangaVocab>[];
    final Object? rawTargets = json['target_words'];
    if (rawTargets is List) {
      for (final Object? row in rawTargets) {
        if (row is Map) {
          targets.add(SerialMangaVocab.fromJson(Map<String, dynamic>.from(row)));
        }
      }
    }
    final List<SerialMangaVocab> vocab = <SerialMangaVocab>[];
    final Object? rawVocab = json['vocab_list'];
    if (rawVocab is List) {
      for (final Object? row in rawVocab) {
        if (row is Map) {
          vocab.add(SerialMangaVocab.fromJson(Map<String, dynamic>.from(row)));
        }
      }
    }
    final Object? validation = json['validation'];
    bool passed = true;
    if (validation is Map) {
      passed = validation['passed'] != false;
    }
    return SerialMangaChapter(
      chapterId: '${json['chapter_id'] ?? ''}'.trim(),
      storyId: '${json['story_id'] ?? ''}'.trim(),
      bookId: '${json['book_id'] ?? ''}'.trim(),
      chapterNum: (json['chapter_num'] as num?)?.toInt() ?? 1,
      assignDate: '${json['assign_date'] ?? ''}'.trim(),
      chapterTitle: '${json['chapter_title'] ?? ''}'.trim(),
      storyTitle: '${json['story_title'] ?? ''}'.trim(),
      storySynopsis: '${json['story_synopsis'] ?? ''}'.trim(),
      content: '${json['content'] ?? ''}'.trim(),
      enScript: '${json['en_script'] ?? ''}'.trim(),
      targetWords: targets,
      vocabList: vocab.isEmpty ? targets : vocab,
      level: '${json['level'] ?? 'zhongkao'}'.trim(),
      cached: json['cached'] == true,
      validationPassed: passed,
      attempts: (json['attempts'] as num?)?.toInt() ?? 1,
    );
  }

  final String chapterId;
  final String storyId;
  final String bookId;
  final int chapterNum;
  final String assignDate;
  final String chapterTitle;
  final String storyTitle;
  final String storySynopsis;
  final String content;
  final String enScript;
  final List<SerialMangaVocab> targetWords;
  final List<SerialMangaVocab> vocabList;
  final String level;
  final bool cached;
  final bool validationPassed;
  final int attempts;

  String meaningFor(String word) {
    final String key = word.trim().toLowerCase();
    for (final SerialMangaVocab v in vocabList) {
      if (v.word == key) return v.meaning;
    }
    for (final SerialMangaVocab v in targetWords) {
      if (v.word == key) return v.meaning;
    }
    return '';
  }
}

class SerialMangaVocab {
  const SerialMangaVocab({required this.word, this.meaning = ''});

  factory SerialMangaVocab.fromJson(Map<String, dynamic> json) {
    final String word = '${json['word'] ?? ''}'.trim().toLowerCase();
    String meaning = '${json['meaning'] ?? json['gloss'] ?? ''}'.trim();
    if (meaning.isEmpty) {
      // Tolerate {"word": "释义"} shape from older prompts.
      for (final MapEntry<String, dynamic> e in json.entries) {
        if (e.key != 'word' && e.value is String && '$e.value'.trim().isNotEmpty) {
          meaning = '${e.value}'.trim();
          break;
        }
      }
    }
    return SerialMangaVocab(word: word, meaning: meaning);
  }

  final String word;
  final String meaning;
}
