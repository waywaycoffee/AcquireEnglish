import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../presentation/reading_text_spans.dart';

/// One spoken unit for continuous reading (sentence, paragraph, or page chunk).
class ReadingSpeakUnit {
  const ReadingSpeakUnit({
    required this.text,
    required this.startChar,
    required this.endChar,
    required this.firstWordIndex,
    required this.wordCount,
  });

  final String text;
  final int startChar;
  final int endChar;

  /// Absolute word index of the first word in the document.
  final int firstWordIndex;
  final int wordCount;
}

/// Match ECS `normalize_speech_text` / content-addressed TTS hashes.
String normalizeReadingSpeechText(String text) {
  return text
      .trim()
      .split(RegExp(r'\s+'))
      .where((String s) => s.isNotEmpty)
      .join(' ');
}

/// Content-addressed TTS key, identical to ECS `speech_hash`:
/// `sha256("<normalized text>|<voice>|<language>")[:40]`.
String readingSpeechDigest(
  String text, {
  String voice = '',
  String language = 'en',
}) {
  final String payload =
      '${normalizeReadingSpeechText(text)}|'
      '${voice.trim().toLowerCase()}|'
      '${language.trim().toLowerCase().isEmpty ? 'en' : language.trim().toLowerCase()}';
  return sha256.convert(utf8.encode(payload)).toString().substring(0, 40);
}

/// Mirror ECS `voice_segment`: lowercase, unsafe chars folded to '-'.
String readingVoiceSegment(String voice) {
  final String cleaned = (voice.trim().isEmpty ? 'default' : voice.trim())
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9_\-]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  return cleaned.isEmpty ? 'default' : cleaned;
}

/// Server-relative mp3 path for already generated speech, or null when empty.
String? readingCachedSpeechPath(
  String text, {
  required String voice,
  String language = 'en',
}) {
  final String spoken = normalizeReadingSpeechText(text);
  if (spoken.isEmpty) return null;
  final String digest = readingSpeechDigest(
    spoken,
    voice: voice,
    language: language,
  );
  return '/media/reading/tts/${readingVoiceSegment(voice)}/$digest.mp3';
}

/// Split [text] into sentence units with absolute word indices.
List<ReadingSpeakUnit> splitReadingSpeakUnits(String text) {
  final words = tokenizeReadingText(
    text,
  ).where((token) => token.isWord).toList();
  if (words.isEmpty) return const <ReadingSpeakUnit>[];

  final units = <ReadingSpeakUnit>[];
  final endings = RegExp(r'''[.!?…。！？]+[”’"'»）)\]]*|\n[ \t]*\n+''');
  final abbreviation = RegExp(
    r'(?:\b(?:Mr|Mrs|Ms|Dr|Prof|Sr|Jr|St|vs)\.|\b[A-Z]\.)$',
  );
  final attribution = RegExp(r'[ \t]+[a-z]');
  int start = 0;
  int firstWord = 0;

  void addUnit(int end) {
    while (start < end && text[start].trim().isEmpty) {
      start++;
    }
    int lastWord = firstWord;
    while (lastWord < words.length && words[lastWord].start < end) {
      lastWord++;
    }
    final spoken = text.substring(start, end).trimRight();
    if (lastWord > firstWord) {
      units.add(
        ReadingSpeakUnit(
          text: spoken,
          startChar: start,
          endChar: start + spoken.length,
          firstWordIndex: firstWord,
          wordCount: lastWord - firstWord,
        ),
      );
    }
    firstWord = lastWord;
    start = end;
  }

  for (final match in endings.allMatches(text)) {
    final punctuation = match.group(0)!;
    if (punctuation.startsWith('\n')) {
      addUnit(match.start);
      start = match.end;
      continue;
    }
    if (punctuation == '.' &&
        (abbreviation.hasMatch(text.substring(start, match.end)) ||
            (match.end < text.length && text[match.end].trim().isNotEmpty))) {
      continue;
    }
    if (RegExp(r'''[”’"']$''').hasMatch(punctuation) &&
        attribution.matchAsPrefix(text, match.end) != null) {
      continue;
    }
    addUnit(match.end);
  }
  addUnit(text.length);
  return units;
}

/// Group sentences into larger synth units (paragraph / page) to cut CosyVoice RTT.
///
/// ECS `/api/reading/speech` accepts up to 2000 chars; keep a safety margin.
List<ReadingSpeakUnit> splitReadingSpeakChunks(
  String text, {
  int maxChars = 1400,
}) {
  final List<ReadingSpeakUnit> sentences = splitReadingSpeakUnits(text);
  if (sentences.isEmpty) return const <ReadingSpeakUnit>[];
  final int budget = maxChars.clamp(200, 1800);
  final List<ReadingSpeakUnit> chunks = <ReadingSpeakUnit>[];
  final StringBuffer buf = StringBuffer();
  int startChar = sentences.first.startChar;
  int endChar = sentences.first.endChar;
  int firstWord = sentences.first.firstWordIndex;
  int wordCount = 0;

  void flush() {
    final String spoken = buf.toString().trim();
    if (spoken.isEmpty || wordCount <= 0) {
      buf.clear();
      wordCount = 0;
      return;
    }
    chunks.add(
      ReadingSpeakUnit(
        text: spoken,
        startChar: startChar,
        endChar: endChar,
        firstWordIndex: firstWord,
        wordCount: wordCount,
      ),
    );
    buf.clear();
    wordCount = 0;
  }

  for (final ReadingSpeakUnit sentence in sentences) {
    final String piece = sentence.text.trim();
    if (piece.isEmpty) continue;
    final int nextLen = buf.isEmpty
        ? piece.length
        : buf.length + 1 + piece.length;
    if (buf.isNotEmpty && nextLen > budget) {
      flush();
    }
    if (buf.isEmpty) {
      startChar = sentence.startChar;
      firstWord = sentence.firstWordIndex;
      wordCount = 0;
    } else {
      buf.write(' ');
    }
    buf.write(piece);
    endChar = sentence.endChar;
    wordCount += sentence.wordCount;
    if (buf.length > budget && wordCount == sentence.wordCount) {
      flush();
    }
  }
  flush();
  return chunks;
}

/// Match ECS `_doc_segment`: lowercase, non-alnum to `-`, trim hyphens, cap 80.
String readingSharedPackSegment(String raw, {String fallback = 'doc'}) {
  var cleaned = raw.trim().toLowerCase().replaceAll(
    RegExp(r'[^a-z0-9_\-]+'),
    '-',
  );
  cleaned = cleaned.replaceAll(RegExp(r'^-+|-+$'), '');
  if (cleaned.length > 80) cleaned = cleaned.substring(0, 80);
  return cleaned.isEmpty ? fallback : cleaned;
}

/// Public OSS pack, no login: `/media/reading/packs/{doc}/{voice}/page-{n}.json`.
String readingSharedPackRelativePath({
  required String docId,
  required String voice,
  required int pageIndex,
}) {
  final String doc = readingSharedPackSegment(docId);
  final String voiceSeg = readingSharedPackSegment(voice, fallback: 'default');
  return 'media/reading/packs/$doc/$voiceSeg/page-$pageIndex.json';
}

/// Map pack sentence rows → absolute audio URLs keyed by normalized text.
Map<String, String> readingPackUrlByText(
  Map<String, dynamic>? pack, {
  required String Function(String rawUrl) absoluteUrl,
}) {
  if (pack == null) return const <String, String>{};
  final Object? raw = pack['sentences'];
  if (raw is! List) return const <String, String>{};
  final Map<String, String> out = <String, String>{};
  for (final Object? row in raw) {
    if (row is! Map) continue;
    final Map<String, dynamic> item = row is Map<String, dynamic>
        ? row
        : Map<String, dynamic>.from(row);
    final bool ready = item['ready'] == true;
    final String text = normalizeReadingSpeechText('${item['text'] ?? ''}');
    final String url = absoluteUrl('${item['audio_url'] ?? ''}').trim();
    if (!ready || text.isEmpty || url.isEmpty) continue;
    out[text] = url;
  }
  return out;
}

/// True when the pack has at least one ready sentence with audio.
bool readingPackHasPlayableAudio(Map<String, String> packUrls) =>
    packUrls.isNotEmpty;

/// Keep only pack rows whose text really appears on [pageText].
///
/// Packs are pre-generated with the server's own pagination, so `page-N.json`
/// may hold a completely different passage than the page the reader shows.
/// Trusting it would play the wrong audio while highlighting the right words.
Map<String, String> readingPackUrlsInPage(
  String pageText,
  Map<String, String> packUrls,
) {
  if (packUrls.isEmpty) return const <String, String>{};
  final String page = normalizeReadingSpeechText(pageText).toLowerCase();
  if (page.isEmpty) return const <String, String>{};
  final Map<String, String> out = <String, String>{};
  packUrls.forEach((String text, String url) {
    if (text.isEmpty || url.isEmpty) return;
    if (page.contains(text.toLowerCase())) out[text] = url;
  });
  return out;
}

/// True when every speak unit has a ready pack URL.
bool readingPackCoversUnits(
  List<ReadingSpeakUnit> units,
  Map<String, String> packUrls,
) {
  if (units.isEmpty || packUrls.isEmpty) return false;
  for (final ReadingSpeakUnit unit in units) {
    final String key = normalizeReadingSpeechText(unit.text);
    final String? url = packUrls[key];
    if (url == null || url.isEmpty) return false;
  }
  return true;
}

/// Build speak units from pack sentence order (server split) so URLs always match.
List<ReadingSpeakUnit> speakUnitsFromReadingPack(
  String pageText,
  Map<String, dynamic>? pack,
) {
  if (pack == null) return const <ReadingSpeakUnit>[];
  final Object? raw = pack['sentences'];
  if (raw is! List || raw.isEmpty) return const <ReadingSpeakUnit>[];

  final List<ReadingToken> tokens = tokenizeReadingText(pageText);
  final List<int> wordAbs = <int>[
    for (int i = 0; i < tokens.length; i++)
      if (tokens[i].isWord) i,
  ];
  if (wordAbs.isEmpty) return const <ReadingSpeakUnit>[];

  int charCursor = 0;
  final List<ReadingSpeakUnit> units = <ReadingSpeakUnit>[];

  for (final Object? row in raw) {
    if (row is! Map) continue;
    final Map<String, dynamic> item = row is Map<String, dynamic>
        ? row
        : Map<String, dynamic>.from(row);
    if (item['ready'] != true) continue;
    final String spoken = normalizeReadingSpeechText('${item['text'] ?? ''}');
    final String url = '${item['audio_url'] ?? ''}'.trim();
    if (spoken.isEmpty || url.isEmpty) continue;

    final String firstToken = spoken.split(' ').first;
    int startChar = pageText.indexOf(firstToken, charCursor);
    if (startChar < 0) {
      startChar = pageText.toLowerCase().indexOf(
        firstToken.toLowerCase(),
        charCursor,
      );
    }
    if (startChar < 0) {
      startChar = charCursor.clamp(0, pageText.length);
    }
    final int spokenWords = spoken
        .split(' ')
        .where((String w) => RegExp(r'[A-Za-z]').hasMatch(w))
        .length
        .clamp(1, 500);
    int endChar = startChar;
    int matched = 0;
    for (int wi = 0; wi < wordAbs.length; wi++) {
      final ReadingToken t = tokens[wordAbs[wi]];
      if (t.end <= startChar) continue;
      endChar = t.end;
      matched += 1;
      if (matched >= spokenWords) break;
    }
    if (endChar <= startChar) {
      endChar = (startChar + spoken.length).clamp(0, pageText.length);
    }
    charCursor = endChar;

    int firstWord = -1;
    int count = 0;
    for (int wi = 0; wi < wordAbs.length; wi++) {
      final ReadingToken t = tokens[wordAbs[wi]];
      if (t.end <= startChar) continue;
      if (t.start >= endChar) break;
      if (firstWord < 0) firstWord = wi;
      count += 1;
    }
    if (firstWord < 0) {
      firstWord = units.isEmpty
          ? 0
          : units.last.firstWordIndex + units.last.wordCount;
      count = spokenWords;
    }
    units.add(
      ReadingSpeakUnit(
        text: spoken,
        startChar: startChar,
        endChar: endChar,
        firstWordIndex: firstWord,
        wordCount: count,
      ),
    );
  }
  return units;
}

/// Estimated ms per word at the given TTS rate (baseline ~420ms @ 0.75).
int estimatedMsPerWord(double rate) {
  final double r = rate.clamp(0.5, 1.8);
  return (420 * (0.75 / r)).round().clamp(180, 900);
}

/// Match the complete spoken words, never a prefix or a server page number.
/// A single recording can contain several consecutive lines of dialogue.
List<ReadingSpeakUnit> alignPublishedNarration(
  String page,
  List<ReadingSpeakUnit> units,
  Map<String, dynamic> index,
  String voice,
  String Function(String) absoluteUrl,
  Map<String, String> urls,
) {
  if (index.isEmpty) return units;
  final List<ReadingSpeakUnit> result = [];
  final RegExp words = RegExp('[a-z0-9]+');
  final RegExp valid = RegExp(r'^[a-f0-9]{40}$');
  for (int i = 0; i < units.length; i++) {
    final ReadingSpeakUnit first = units[i];
    ReadingSpeakUnit chosen = first;
    for (int j = i; j < units.length && j < i + 10; j++) {
      final ReadingSpeakUnit last = units[j];
      final String text = page.substring(first.startChar, last.endChar).trim();
      final String canonical = words
          .allMatches(text.toLowerCase())
          .map((Match m) => m[0]!)
          .join(' ');
      final String key = sha256
          .convert(utf8.encode(canonical))
          .toString()
          .substring(0, 24);
      final Object? hash = index[key];
      if (hash is! String || !valid.hasMatch(hash)) continue;
      urls[normalizeReadingSpeechText(text)] = absoluteUrl(
        '/media/reading/tts/${readingVoiceSegment(voice)}/$hash.mp3',
      );
      chosen = ReadingSpeakUnit(
        text: text,
        startChar: first.startChar,
        endChar: last.endChar,
        firstWordIndex: first.firstWordIndex,
        wordCount: last.firstWordIndex + last.wordCount - first.firstWordIndex,
      );
      i = j;
      break;
    }
    result.add(chosen);
  }
  return result;
}
