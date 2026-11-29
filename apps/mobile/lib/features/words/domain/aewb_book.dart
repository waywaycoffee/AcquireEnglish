import 'dart:convert';

import 'syllabus_book.dart';

/// AcquireEnglish Word Book. File extension `.aewb` (UTF-8 JSON).
const String kAewbFormat = 'aewb';
const int kAewbVersion = 1;
const int kAewbMaxWords = 8000;
const int kAewbTranscriptLimit = 400;

/// How many characters of a script are sent to the ECS gloss route.
const int kAewbAiExcerptChars = 12000;

const String _kStopwordSource = '''
a an the and or but if as at by for from in into of on onto to with without
is am are was were be been being do does did doing have has had having
i you he she it we they me him her us them my your his its our their
this that these those what which who whom whose
not no nor so than then too very just also only own same
there here when where why how
can could should would will may might must shall
about above after again against all any both each few more most other some such
up down out off over under
well like yeah yes yep okay oh ah uh um hey hi hello gonna wanna gotta nah
im ive youre hes shes were theyre dont doesnt didnt cant wont isnt arent
wasnt werent its i'm you're he's she's we're they're i've you've we've
they've don't doesn't didn't can't won't isn't aren't wasn't weren't
''';

final Set<String> _stopwords = _kStopwordSource
    .split(RegExp(r'\s+'))
    .where((String word) => word.isNotEmpty)
    .map((String word) => word.toLowerCase())
    .toSet();

final RegExp _token = RegExp(r"[A-Za-z]+(?:'[A-Za-z]+)?");
final RegExp _tag = RegExp(
  r'<[^>]+>|\{[^}]*\}|\[[^\]]{0,40}\]|\([^)]{0,40}\)',
);
final RegExp _speaker = RegExp(r"^[A-Z][A-Z0-9 .'’-]{1,24}:\s+");
final RegExp _note = RegExp(
  r'^(WEBVTT|NOTE|STYLE|Kind:|Language:)',
  caseSensitive: false,
);

class AewbException implements Exception {
  AewbException(this.message);

  final String message;

  @override
  String toString() => message;
}

class AewbVocabDraft {
  const AewbVocabDraft({
    required this.source,
    required this.words,
    this.message = '',
    this.title = '',
  });

  factory AewbVocabDraft.fromJson(Map<String, dynamic> json) {
    final List<SyllabusWord> words = <SyllabusWord>[];
    final Object? raw = json['words'];
    if (raw is List) {
      for (final Object? item in raw) {
        if (item is! Map) continue;
        final SyllabusWord word = SyllabusWord.fromJson(
          Map<String, dynamic>.from(item),
        );
        if (word.word.isNotEmpty) words.add(word);
      }
    }
    return AewbVocabDraft(
      source: '${json['source'] ?? 'offline'}'.trim(),
      words: List<SyllabusWord>.unmodifiable(words),
      message: '${json['message'] ?? ''}'.trim(),
      title: '${json['title'] ?? ''}'.trim(),
    );
  }

  /// `offline` when ECS only extracted forms, `deepseek` when glosses were filled.
  final String source;
  final List<SyllabusWord> words;
  final String message;
  final String title;

  bool get usedAi => source == 'deepseek';
}

String importTitleFromFileName(String name) {
  final String base = name.trim().replaceAll('\\', '/').split('/').last;
  return base
      .replaceAll(
        RegExp(
          r'\.(aewb|json|txt|csv|tsv|srt|vtt|ass|xlsx|xls)$',
          caseSensitive: false,
        ),
        '',
      )
      .trim();
}

/// Unique lowercase content words from a transcript, SRT/VTT, or plain text.
///
/// These are surface forms with function words removed, not a linguistic
/// lemmatizer. Creators who need true lemmas should edit the `.aewb` file
/// or ask the ECS gloss route to normalize them.
List<SyllabusWord> wordsFromTranscript(
  String raw, {
  int limit = kAewbTranscriptLimit,
}) {
  final int cap = limit < 1 ? kAewbTranscriptLimit : limit;
  final Map<String, int> counts = <String, int>{};
  for (final String line in raw.split(RegExp(r'\r?\n'))) {
    final String cleaned = _cleanTranscriptLine(line);
    if (cleaned.isEmpty) continue;
    for (final RegExpMatch match in _token.allMatches(cleaned)) {
      final String token = _normalizeToken(match.group(0) ?? '');
      if (token.isEmpty) continue;
      counts[token] = (counts[token] ?? 0) + 1;
    }
  }
  final List<MapEntry<String, int>> ranked = counts.entries.toList()
    ..sort((MapEntry<String, int> a, MapEntry<String, int> b) {
      final int byCount = b.value.compareTo(a.value);
      if (byCount != 0) return byCount;
      return a.key.compareTo(b.key);
    });
  return <SyllabusWord>[
    for (final MapEntry<String, int> entry in ranked.take(cap))
      SyllabusWord(word: entry.key),
  ];
}

String _cleanTranscriptLine(String line) {
  String text = line.trim();
  if (text.isEmpty || text.startsWith('#')) return '';
  if (_note.hasMatch(text)) return '';
  if (RegExp(r'^\d+$').hasMatch(text)) return '';
  if (text.contains('-->')) return '';
  if (text.startsWith('Dialogue:')) {
    final List<String> parts = text.split(',');
    if (parts.length >= 10) {
      text = parts.sublist(9).join(',');
    }
  }
  text = text.replaceAll(_tag, ' ');
  text = text.replaceFirst(_speaker, '');
  return text.trim();
}

String _normalizeToken(String raw) {
  String word = raw.toLowerCase();
  if (word.endsWith("'s") && word.length > 3) {
    word = word.substring(0, word.length - 2);
  }
  if (word.length < 3 || _stopwords.contains(word)) return '';
  return word;
}

String _normalizeSourceType(String raw) {
  switch (raw.trim().toLowerCase()) {
    case 'transcript':
    case 'srt':
    case 'subtitle':
      return 'transcript';
    case 'ai':
    case 'deepseek':
      return 'ai';
    case 'creator':
      return 'creator';
    case 'import':
    case 'csv':
    case 'txt':
      return 'import';
    default:
      return 'manual';
  }
}

String _normalizeHeadword(String raw) {
  return raw
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r"[^a-z'\s-]"), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

/// Parse an AcquireEnglish word book (`.aewb` / JSON).
SyllabusBook parseAewb(String raw) {
  final String text = raw.startsWith('\uFEFF') ? raw.substring(1) : raw;
  final Object? data;
  try {
    data = jsonDecode(text);
  } on FormatException {
    throw AewbException('无法读取爱快词书。请使用 UTF-8 的 .aewb 文件。');
  }
  if (data is! Map) {
    throw AewbException('爱快词书必须是一个 JSON 对象。');
  }
  final Map<String, dynamic> json = Map<String, dynamic>.from(data);
  final String format = '${json['format'] ?? ''}'.trim().toLowerCase();
  if (format != kAewbFormat) {
    throw AewbException('这不是爱快词书。文件需要 "format": "aewb"。');
  }
  final Object? rawVersion = json['version'];
  final int? version = rawVersion is num
      ? rawVersion.toInt()
      : int.tryParse('${rawVersion ?? ''}'.trim());
  if (version != kAewbVersion) {
    throw AewbException('这版词书需要更新爱快英语后再导入。');
  }
  final String title = '${json['title'] ?? ''}'.trim();
  if (title.isEmpty) {
    throw AewbException('词书缺少标题。');
  }
  if (title.length > 80) {
    throw AewbException('词书标题请控制在 80 字以内。');
  }
  final String id = _readId('${json['id'] ?? ''}');
  final Object? rawWords = json['words'];
  if (rawWords is! List || rawWords.isEmpty) {
    throw AewbException('词书里没有单词。');
  }
  if (rawWords.length > kAewbMaxWords) {
    throw AewbException('一本爱快词书最多 $kAewbMaxWords 条。');
  }
  final List<SyllabusWord> words = <SyllabusWord>[];
  final Set<String> seen = <String>{};
  for (final Object? item in rawWords) {
    final SyllabusWord? word = _readWord(item);
    if (word == null || !seen.add(word.word)) continue;
    words.add(word);
  }
  if (words.isEmpty) {
    throw AewbException('词书里没有可用的英文词条。');
  }
  final bool hasCommerce = json['commerce'] is Map || json['marketplace'] is Map;
  SyllabusMarketplace marketplace = SyllabusMarketplace.empty;
  if (hasCommerce) {
    final Object? marketRaw = json['commerce'] ?? json['marketplace'];
    marketplace = SyllabusMarketplace.fromJson(
      Map<String, dynamic>.from(marketRaw! as Map),
    );
    if (marketplace.bookId.isEmpty) {
      marketplace = SyllabusMarketplace(
        bookId: id,
        author: marketplace.author,
        license: marketplace.license.isEmpty ? 'personal' : marketplace.license,
        sku: marketplace.sku,
        priceCents: marketplace.priceCents,
        currency: marketplace.currency,
      );
    } else if (marketplace.license.isEmpty) {
      marketplace = SyllabusMarketplace(
        bookId: marketplace.bookId,
        author: marketplace.author,
        license: 'personal',
        sku: marketplace.sku,
        priceCents: marketplace.priceCents,
        currency: marketplace.currency,
      );
    }
  }
  final Object? source = json['source'];
  String sourceType = 'manual';
  String sourceNote = '';
  if (source is Map) {
    sourceType = _normalizeSourceType('${source['type'] ?? ''}');
    sourceNote = '${source['note'] ?? ''}'.trim();
    if (sourceNote.isEmpty) {
      sourceNote = '${source['title'] ?? ''}'.trim();
    }
  }
  if (sourceNote.length > 200) {
    sourceNote = sourceNote.substring(0, 200);
  }
  String disclaimer = '${json['disclaimer'] ?? ''}'.trim();
  if (disclaimer.isEmpty) {
    disclaimer = marketplace.hasListPrice
        ? '创作者词书。标价仅作日后市集信息，当前不单本收费，词书随会员使用。'
        : '用户导入的爱快词书。';
  }
  String examTag = '${json['examTag'] ?? ''}'.trim();
  if (examTag.isEmpty) examTag = 'IMPORT';
  return SyllabusBook(
    id: id,
    title: title,
    examTag: examTag,
    disclaimer: disclaimer,
    words: List<SyllabusWord>.unmodifiable(words),
    builtin: false,
    kind: SyllabusBookKind.fromName('${json['kind'] ?? ''}'),
    marketplace: marketplace,
    sourceType: sourceType,
    sourceNote: sourceNote,
  );
}

String _readId(String raw) {
  final String id = raw.trim();
  if (id.isEmpty) return '';
  if (isSceneMemoryBookId(id)) {
    throw AewbException('不能使用系统词书 id。');
  }
  if (id.length > 80 || !RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(id)) {
    throw AewbException('词书 id 只能包含字母、数字、下划线和连字符。');
  }
  return id;
}

SyllabusWord? _readWord(Object? item) {
  String head = '';
  String gloss = '';
  String phonetic = '';
  String example = '';
  if (item is String) {
    head = item;
  } else if (item is Map) {
    head = '${item['word'] ?? ''}'.trim();
    gloss = '${item['gloss'] ?? ''}'.trim();
    phonetic = '${item['phonetic'] ?? item['ipa'] ?? ''}'.trim();
    example = '${item['example'] ?? ''}'.trim();
  } else {
    return null;
  }
  final String word = _normalizeHeadword(head);
  if (word.length < 2) return null;
  if (gloss.length > 80) gloss = gloss.substring(0, 80);
  if (phonetic.length > 80) phonetic = phonetic.substring(0, 80);
  if (example.length > 240) example = example.substring(0, 240);
  return SyllabusWord(
    word: word,
    gloss: gloss,
    ipa: phonetic,
    example: example,
  );
}

/// Serialize a book as `.aewb` JSON for creators.
String encodeAewb(SyllabusBook book) {
  final Map<String, Object?> doc = <String, Object?>{
    'format': kAewbFormat,
    'version': kAewbVersion,
    'id': book.id,
    'title': book.title,
    'kind': book.kind.storageName,
    'lang': 'en',
    'source': <String, String>{
      'type': book.sourceType.isEmpty ? 'manual' : book.sourceType,
      'note': book.sourceNote,
    },
    if (!book.marketplace.isBlank) 'commerce': book.marketplace.toJson(),
    'words': <Map<String, String>>[
      for (final SyllabusWord word in book.words)
        <String, String>{
          'word': word.word,
          'gloss': word.gloss,
          if (word.ipa.isNotEmpty) 'phonetic': word.ipa,
          if (word.example.isNotEmpty) 'example': word.example,
        },
    ],
  };
  return const JsonEncoder.withIndent('  ').convert(doc);
}
