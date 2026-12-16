// OCR may read the crossbar on the f in “lift” as another t.
// Require a verb slot and an object, leaving names and unrelated text alone.
final RegExp _mistakenLift = RegExp(
  r"\b([Cc]an(?:not|['’]t)?\s+)litt(?=\s+(?:it|this|that|them|the|a|my|your)\b)",
);

String correctTapOcr(String text) =>
    text.replaceAllMapped(_mistakenLift, (Match m) => '${m[1]}lift');

/// Apply the same filtering to server captions, old cached pages and live OCR.
/// Do this before selecting words, truncating context or splitting sentences.
// OCR can drop the leading I in Illustrated or confuse I, l and 1. Limit
// this tolerance to a byline so the actual story text remains verbatim.
final RegExp _credits = RegExp(
  r'\b(?:(?<!\b(?:is|was|were|are|been) )(?:[il1]{1,3}ustrat(?:ed|ions?)|written|adapted|retold|translated|photographed|photographs?|photos?)\s*by\b'
  r'|photo\s*credits?|isbn|all\s*rights\s*reserved|copyright|word\s*count'
  r'|fountas\s*(?:&|and)?\s*pinnell|reading\s*recovery|dra(?=\b|\d)'
  r'|correlation(?=\s*(?:$|[:\d]|level|fountas|dra|reading))'
  r'|(?:reading|learning)\s*a[-– ]?z\b|a\s+leveled\s+book|www\.|https?://)|©',
  caseSensitive: false,
);
final RegExp _level = RegExp(
  r'^(?:a\s+)?(?:reading\s+a-z\s+)?(?:level(?:ed)?\s+[a-z]{1,2}|[a-z]{1,2}\s+leveled\s+book)(?:\s+(?:leveled\s+)?book)?\s*\d*$',
  caseSensitive: false,
);
final RegExp _space = RegExp(r'\s+');
final RegExp _latin = RegExp("[a-zA-Z]+(?:['’][a-zA-Z]+)*");
final RegExp _end = RegExp(r'''[.!?]["'”’]?$''');
final RegExp _caps = RegExp(r'(?:\b[a-z]?[A-Z]{2,}\b[\s,;:|/–—-]*){3,}');
// Some OCR passes omit the lettering around an image but keep its caption.
// Only drop a caption when the story starts afresh with the same name.
final RegExp _captionPrefix = RegExp(
  r'^([A-Z][a-z]+)\s+[a-z]+ing(?:\s+[a-z]+){1,8}\s+(?=\1\s+[a-z]+\b)',
);
final RegExp _sentence = RegExp(r'''(?<=[.!?])\s+|(?<=[.!?]["'”’])\s+''');
final RegExp _chinese = RegExp(r'[\u3400-\u9fff]');

String _flat(String text) => text.trim().replaceAll(_space, ' ');

bool _titleOnly(String line, String title) {
  if (title.isEmpty) return false;
  final String label = _flat(line).toLowerCase();
  final String name = _flat(title).toLowerCase();
  return label == name ||
      (label.startsWith('$name ') &&
          _level.hasMatch(label.substring(name.length).trim()));
}

/// A repeated uppercase band on a photo can enclose an unpunctuated caption.
/// Preserve both the preceding complete sentences and the mixed-case story
/// that resumes after the band. Do not throw away single acronyms or dialogue.
String _withoutPhotoText(String original) {
  final String text = original.replaceFirst(_captionPrefix, '');
  final List<RegExpMatch> bands = _caps.allMatches(text).toList();
  if (bands.isEmpty) return text;
  if (bands.length > 1 &&
      RegExp(
        '[.!?]',
      ).hasMatch(text.substring(bands.first.end, bands.last.start))) {
    return text;
  }
  final String before = text.substring(0, bands.first.start).trim();
  final String after = text.substring(bands.last.end).trim();
  final bool noisy =
      bands.length > 1 ||
      _latin.allMatches(bands.first[0]!).length >= 5 ||
      RegExp('[A-Z]{9,}').hasMatch(bands.first[0]!);
  if (!noisy || (before.isNotEmpty && !_end.hasMatch(before))) return text;
  if (after.isEmpty || RegExp(r'^[.!?]+$').hasMatch(after)) {
    // A normal all-caps sentence may be intentional emphasis.
    return _end.hasMatch(text) && bands.length == 1 ? text : before;
  }
  return <String>[
    if (before.isNotEmpty) before,
    after.replaceFirst(_captionPrefix, ''),
  ].join(' ');
}

bool usablePageText(String line) {
  final List<String> words = _latin
      .allMatches(line)
      .map((Match m) => m[0]!)
      .toList();
  if (words.isEmpty ||
      _credits.hasMatch(line) ||
      _level.hasMatch(line) ||
      RegExp('[~=©]').hasMatch(line) ||
      _withoutPhotoText(line) != line) {
    return false;
  }
  if (RegExp(
        r'\b(?:[a-z]{1,2} ){4,}[a-z]{1,2}\b',
        caseSensitive: false,
      ).hasMatch(line) &&
      !RegExp(
        r'\b(?:I|he|we|it|is|my|do|go|in|on|up|at|to|me|so|if)\b',
        caseSensitive: false,
      ).hasMatch(line)) {
    return false;
  }
  final int fragments = words
      .where(
        (String w) =>
            w.length == 1 && !const <String>{'a', 'A', 'I'}.contains(w),
      )
      .length;
  return fragments * 5 < words.length && words.any((String w) => w.length >= 2);
}

bool canTeachBookText(String text) =>
    usablePageText(text) &&
    !RegExp('[|_<>~¢=]').hasMatch(text) &&
    RegExp('[A-Za-z]{2,}').allMatches(text).length >= 2;

/// Credit tables often split labels, authors and numbers into separate OCR
/// lines. Once a credit block is present retain only actual story sentences.
bool _storyAmongCredits(String text) =>
    _end.hasMatch(text) &&
    RegExp(r'\b[a-z]{2,}\b').hasMatch(text) &&
    !RegExp(r'\b(?:inc|llc|ltd|corp)\.', caseSensitive: false).hasMatch(text);

String companionBookText(String text, {required String title}) {
  final String name = _flat(title);
  final RegExp footer = RegExp(
    (name.isEmpty ? '' : '(?:${RegExp.escape(name)}\\s*)?') +
        r'[•·|¢]\s*Level\s+(?:[A-Z]|aa)\b',
    caseSensitive: false,
  );
  final bool hasFooter = footer.hasMatch(text);
  final String body = _withoutPhotoText(text.trim());
  final bool credits = _credits.hasMatch(body);
  final List<String> kept = <String>[];
  for (final String raw in body.split(RegExp(r'[\r\n]+'))) {
    String line = _flat(raw);
    if (line.isEmpty || _titleOnly(line, name) || _level.hasMatch(line)) {
      continue;
    }
    if (hasFooter) {
      if (name.isEmpty &&
          footer.hasMatch(line) &&
          !_end.hasMatch(line.split(footer).first.trim())) {
        continue;
      }
      // Distinguish folios on a merged spread from numbers in the story.
      line = _flat(line.replaceAll(footer, ' '))
          .replaceAllMapped(
            RegExp(
              r'(^|[.!?]\s+)\d{1,3}\s+(?=(?:I|We|He|She|They|It|This|That|The|My)\s)',
            ),
            (Match m) => m[1]!,
          )
          .replaceFirst(RegExp(r'(?<=[.!?])\s+\d{1,3}$'), '')
          .trim();
    }
    if (line.isEmpty || _titleOnly(line, name)) continue;
    if (credits) {
      for (final String part in line.split(_sentence)) {
        if (_storyAmongCredits(part) &&
            !_titleOnly(part, name) &&
            usablePageText(part)) {
          kept.add(part);
        }
      }
    } else if (usablePageText(line)) {
      kept.add(line);
    }
  }
  return correctTapOcr(kept.join(' '));
}

bool companionIsCreditsPage(String text, {required String title}) {
  final String compact = _flat(text);
  if (compact.isEmpty) return false;
  return (_titleOnly(compact, title) ||
          _credits.hasMatch(compact) ||
          _level.hasMatch(compact) ||
          RegExp(
            r'[•·|¢]\s*Level\s+[a-z]{1,2}\b',
            caseSensitive: false,
          ).hasMatch(compact)) &&
      companionBookText(text, title: title).isEmpty;
}

/// A translation never stands in for a missing English page.
String companionPageText(String text, {required String title}) {
  final List<String> lines = text.split(RegExp(r'[\r\n]+'));
  final List<String> translation = <String>[];
  final List<String> english = <String>[];
  for (final String line in lines) {
    if (_chinese.hasMatch(line) && !RegExp('^[A-Za-z]').hasMatch(line.trim())) {
      if (!_credits.hasMatch(line)) translation.add(line.trim());
    } else {
      english.add(line);
    }
  }
  final String story = companionBookText(english.join('\n'), title: title);
  return story.isEmpty ? '' : <String>[story, ...translation].join('\n');
}

String bookCaption(Iterable<String> lines, {String title = ''}) =>
    companionBookText(lines.join('\n'), title: title);
