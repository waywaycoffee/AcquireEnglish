/// Auto-built custom book from favorited / collected words (情景记忆).
const String kSceneMemoryBookId = 'scene_memory';

const String kSceneMemoryBookTitle = '情景记忆';

bool isSceneMemoryBookId(String id) =>
    id.trim() == kSceneMemoryBookId;

/// Prefer our media host when syllabus still points at the upstream CDN.
String rewriteAtlasMediaUrl(String raw) {
  final String url = raw.trim();
  if (url.isEmpty) return '';
  const String lei = 'https://0xlei.tech/words/atlas/';
  const String gh =
      'https://raw.githubusercontent.com/designfuchen/word-atlas/main/public/atlas/';
  const String ours =
      'https://acquireenglish.curlhairai.com/media/misc/word_atlas/';
  if (url.startsWith(lei)) {
    return '$ours${url.substring(lei.length)}';
  }
  if (url.startsWith(gh)) {
    return '$ours${url.substring(gh.length)}';
  }
  return url;
}

enum SyllabusBookKind {
  word,
  pattern,
  foundation;

  static SyllabusBookKind fromName(String? raw) {
    switch ((raw ?? '').trim().toLowerCase()) {
      case 'pattern':
      case 'sentence':
      case '短语':
      case '句型':
        return SyllabusBookKind.pattern;
      case 'foundation':
      case 'phonics':
      case 'ipa':
      case '零基础':
      case '音标':
      case '自然拼读':
        return SyllabusBookKind.foundation;
      default:
        return SyllabusBookKind.word;
    }
  }

  String get storageName => switch (this) {
    SyllabusBookKind.word => 'word',
    SyllabusBookKind.pattern => 'pattern',
    SyllabusBookKind.foundation => 'foundation',
  };

  String get labelCn => switch (this) {
    SyllabusBookKind.word => '词书',
    SyllabusBookKind.pattern => '句型书',
    SyllabusBookKind.foundation => '零基础',
  };
}

class SyllabusWord {
  const SyllabusWord({
    required this.word,
    this.gloss = '',
    this.ipa = '',
    this.cefr = '',
    this.topic = '',
    this.example = '',
    this.exampleZh = '',
    this.imageUrl = '',
    this.audioUk = '',
    this.audioUs = '',
    this.audioEx = '',
  });

  factory SyllabusWord.fromJson(Map<String, dynamic> json) => SyllabusWord(
    word: '${json['word'] ?? ''}'.trim().toLowerCase(),
    gloss: '${json['gloss'] ?? ''}'.trim(),
    ipa: '${json['ipa'] ?? json['phonetic'] ?? json['uk'] ?? ''}'.trim(),
    cefr: '${json['cefr'] ?? ''}'.trim(),
    topic: '${json['topic'] ?? ''}'.trim(),
    example: '${json['example'] ?? json['exampleEn'] ?? ''}'.trim(),
    exampleZh: '${json['exampleZh'] ?? ''}'.trim(),
    imageUrl: rewriteAtlasMediaUrl(
      '${json['image'] ?? json['imageUrl'] ?? ''}'.trim(),
    ),
    audioUk: rewriteAtlasMediaUrl('${json['audioUk'] ?? ''}'.trim()),
    audioUs: rewriteAtlasMediaUrl('${json['audioUs'] ?? ''}'.trim()),
    audioEx: rewriteAtlasMediaUrl('${json['audioEx'] ?? ''}'.trim()),
  );

  final String word;
  final String gloss;

  /// Optional Word Atlas / illustrated lexicon fields (ignored when empty).
  final String ipa;
  final String cefr;
  final String topic;
  final String example;
  final String exampleZh;
  final String imageUrl;
  final String audioUk;
  final String audioUs;
  final String audioEx;

  bool get hasIllustration => imageUrl.isNotEmpty;
  bool get hasAudio =>
      audioUk.isNotEmpty || audioUs.isNotEmpty || audioEx.isNotEmpty;
  bool get hasExample => example.isNotEmpty;

  /// Prefer UK recording, then US, then example audio.
  String get preferredAudioUrl {
    if (audioUk.isNotEmpty) return audioUk;
    if (audioUs.isNotEmpty) return audioUs;
    return audioEx;
  }

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{
      'word': word,
      'gloss': gloss,
    };
    void put(String key, String value) {
      if (value.isNotEmpty) out[key] = value;
    }

    put('ipa', ipa);
    put('cefr', cefr);
    put('topic', topic);
    put('example', example);
    put('exampleZh', exampleZh);
    put('image', imageUrl);
    put('audioUk', audioUk);
    put('audioUs', audioUs);
    put('audioEx', audioEx);
    return out;
  }
}

/// Future word-book marketplace metadata. A positive [priceCents] is a list
/// price only — the app does not sell individual books from this object.
class SyllabusMarketplace {
  const SyllabusMarketplace({
    this.bookId = '',
    this.author = '',
    this.license = '',
    this.sku = '',
    this.priceCents = 0,
    this.currency = 'CNY',
  });

  static const SyllabusMarketplace empty = SyllabusMarketplace();

  factory SyllabusMarketplace.fromJson(Map<String, dynamic>? json) {
    if (json == null || json.isEmpty) return empty;
    final Object? rawPrice = json['priceCents'] ?? json['price_cents'];
    final int price = rawPrice is num
        ? rawPrice.toInt()
        : int.tryParse('${rawPrice ?? ''}'.trim()) ?? 0;
    final String currency = '${json['currency'] ?? 'CNY'}'.trim();
    return SyllabusMarketplace(
      bookId: '${json['bookId'] ?? json['book_id'] ?? ''}'.trim(),
      author: '${json['author'] ?? ''}'.trim(),
      license: '${json['license'] ?? ''}'.trim(),
      sku: '${json['sku'] ?? ''}'.trim(),
      priceCents: price.clamp(0, 1000000).toInt(),
      currency: currency.isEmpty ? 'CNY' : currency,
    );
  }

  final String bookId;
  final String author;
  final String license;
  final String sku;
  final int priceCents;
  final String currency;

  bool get isBlank =>
      bookId.isEmpty &&
      author.isEmpty &&
      license.isEmpty &&
      sku.isEmpty &&
      priceCents <= 0;

  /// List price for a later marketplace. Never starts a checkout.
  bool get hasListPrice => priceCents > 0;

  Map<String, Object?> toJson() => <String, Object?>{
    'bookId': bookId,
    'author': author,
    'license': license.isEmpty ? 'personal' : license,
    'sku': sku,
    'priceCents': priceCents,
    'currency': currency.isEmpty ? 'CNY' : currency,
  };
}

class SyllabusBook {
  const SyllabusBook({
    required this.id,
    required this.title,
    required this.examTag,
    required this.words,
    this.disclaimer = '',
    this.builtin = true,
    this.kind = SyllabusBookKind.word,
    this.coverUrl = '',
    this.marketplace = SyllabusMarketplace.empty,
    this.sourceType = '',
    this.sourceNote = '',
  });

  factory SyllabusBook.fromJson(
    Map<String, dynamic> json, {
    bool builtin = true,
  }) {
    final List<SyllabusWord> words = <SyllabusWord>[];
    final Object? raw = json['words'];
    if (raw is List) {
      for (final Object? item in raw) {
        if (item is Map) {
          final SyllabusWord word = SyllabusWord.fromJson(
            Map<String, dynamic>.from(item),
          );
          if (word.word.isNotEmpty) words.add(word);
        } else if (item is String && item.trim().isNotEmpty) {
          words.add(SyllabusWord(word: item.trim().toLowerCase()));
        }
      }
    }
    final Object? source = json['source'];
    String sourceType = '${json['sourceType'] ?? ''}'.trim();
    String sourceNote = '${json['sourceNote'] ?? ''}'.trim();
    if (source is Map) {
      if (sourceType.isEmpty) {
        sourceType = '${source['type'] ?? ''}'.trim();
      }
      if (sourceNote.isEmpty) {
        sourceNote = '${source['note'] ?? source['title'] ?? ''}'.trim();
      }
    }
    final Object? marketRaw = json['marketplace'] ?? json['commerce'];
    return SyllabusBook(
      id: '${json['id'] ?? ''}'.trim(),
      title: '${json['title'] ?? ''}'.trim(),
      examTag: '${json['examTag'] ?? ''}'.trim(),
      disclaimer: '${json['disclaimer'] ?? ''}'.trim(),
      words: List<SyllabusWord>.unmodifiable(words),
      builtin: json['builtin'] as bool? ?? builtin,
      kind: SyllabusBookKind.fromName('${json['kind'] ?? ''}'),
      coverUrl: '${json['coverUrl'] ?? json['cover_url'] ?? ''}'.trim(),
      marketplace: marketRaw is Map
          ? SyllabusMarketplace.fromJson(Map<String, dynamic>.from(marketRaw))
          : SyllabusMarketplace.empty,
      sourceType: sourceType,
      sourceNote: sourceNote,
    );
  }

  final String id;
  final String title;
  final String examTag;
  final String disclaimer;
  final List<SyllabusWord> words;
  final bool builtin;
  final SyllabusBookKind kind;
  final String coverUrl;
  final SyllabusMarketplace marketplace;
  final String sourceType;
  final String sourceNote;

  int get wordCount => words.length;

  bool get isPatternBook => kind == SyllabusBookKind.pattern;

  bool get isFoundationBook => kind == SyllabusBookKind.foundation;

  SyllabusBook copyWith({
    String? id,
    String? title,
    String? examTag,
    String? disclaimer,
    List<SyllabusWord>? words,
    bool? builtin,
    SyllabusBookKind? kind,
    String? coverUrl,
    SyllabusMarketplace? marketplace,
    String? sourceType,
    String? sourceNote,
  }) {
    return SyllabusBook(
      id: id ?? this.id,
      title: title ?? this.title,
      examTag: examTag ?? this.examTag,
      disclaimer: disclaimer ?? this.disclaimer,
      words: words ?? this.words,
      builtin: builtin ?? this.builtin,
      kind: kind ?? this.kind,
      coverUrl: coverUrl ?? this.coverUrl,
      marketplace: marketplace ?? this.marketplace,
      sourceType: sourceType ?? this.sourceType,
      sourceNote: sourceNote ?? this.sourceNote,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'title': title,
    'examTag': examTag,
    'disclaimer': disclaimer,
    'builtin': builtin,
    'kind': kind.storageName,
    if (coverUrl.isNotEmpty) 'coverUrl': coverUrl,
    if (!marketplace.isBlank) 'marketplace': marketplace.toJson(),
    if (sourceType.isNotEmpty) 'sourceType': sourceType,
    if (sourceNote.isNotEmpty) 'sourceNote': sourceNote,
    'words': words.map((SyllabusWord w) => w.toJson()).toList(),
  };
}

/// Parse CSV/TXT word lists: one word per line, or `word,gloss`.
/// When [allowPhrases] is true, keeps multi-word lines for 句型书 import.
List<SyllabusWord> parseSyllabusImport(
  String raw, {
  bool allowPhrases = false,
}) {
  final List<SyllabusWord> out = <SyllabusWord>[];
  final Set<String> seen = <String>{};
  for (final String line in raw.split(RegExp(r'\r?\n'))) {
    final String trimmed = line.trim();
    if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
    String word;
    String gloss = '';
    final int comma = trimmed.indexOf(',');
    if (comma > 0) {
      word = trimmed.substring(0, comma).trim();
      gloss = trimmed.substring(comma + 1).trim();
    } else if (trimmed.contains('\t')) {
      final List<String> parts = trimmed.split('\t');
      word = parts.first.trim();
      gloss = parts.length > 1 ? parts[1].trim() : '';
    } else {
      word = trimmed;
    }
    if (allowPhrases) {
      word = word
          .toLowerCase()
          .replaceAll(RegExp(r"[^a-z'\s]+"), ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
    } else {
      word = word.toLowerCase().replaceAll(RegExp("[^a-z'-]"), '');
    }
    if (word.length < 2 || !seen.add(word)) continue;
    out.add(SyllabusWord(word: word, gloss: gloss));
  }
  return out;
}

String syllabusReviewKey(String bookId, String word) =>
    'syllabus:$bookId:${word.trim().toLowerCase()}';
