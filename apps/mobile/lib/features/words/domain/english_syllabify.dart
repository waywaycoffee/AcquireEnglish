/// English orthographic syllabification + TTS-friendly speak forms.
///
/// Port of `tools/phonics/syllabify.py` (AcquireEnglish phonics spec v1.0).
/// Teaching / display syllables come from the rule pipeline; [speakText] for
/// each syllable is a respelling so device/cloud TTS does not misread chunks
/// like `tion` / `ble` / open CV nuclei.
library;

const String _kVowels = 'aeiou';
const String _kCons = 'bcdfghjklmnpqrstvwxz';

const Set<String> _kTeams = <String>{
  'ai', 'ay', 'au', 'aw', 'ea', 'ee', 'ei', 'ey', 'eu', 'ew',
  'ie', 'oa', 'oe', 'oi', 'oo', 'ou', 'ow', 'oy', 'ue', 'ui', 'uy', 'eau',
};

const Set<String> _kDigraphCons = <String>{
  'sh', 'ch', 'th', 'ph', 'wh', 'ck', 'gh', 'ng',
};

const Set<String> _kLegalOnsets = <String>{
  'b', 'c', 'd', 'f', 'g', 'h', 'j', 'k', 'l', 'm', 'n', 'p', 'q', 'r',
  's', 't', 'v', 'w', 'x', 'y', 'z',
  'bl', 'br', 'ch', 'chr', 'cl', 'cr', 'dr', 'dw', 'fl', 'fr', 'gl', 'gr',
  'gu', 'kn', 'ph', 'pl', 'pr', 'ps', 'qu', 'rh', 'sc', 'sch', 'scr', 'sh',
  'sk', 'sl', 'sm', 'sn', 'sp', 'sph', 'spl', 'spr', 'squ', 'st', 'str',
  'sw', 'th', 'thr', 'tr', 'tw', 'wh', 'wr',
};

const List<String> _kClusterSuffixes = <String>[
  'cious', 'tious', 'tial', 'cial', 'tion', 'sion', 'ture', 'sure', 'cian',
];

const List<String> _kPrefixes = <String>[
  'counter', 'under', 'inter', 'trans', 'super', 'multi', 'semi', 'anti',
  'auto', 'post', 'fore', 'over', 'non', 'mis', 'dis', 'sub', 'in', 'im',
  'un', 're', 'out',
];

/// High-frequency exceptions that rules cannot cover (spec R01).
const Map<String, List<String>> _kExceptions = <String, List<String>>{
  'every': <String>['ev', 'ery'],
  'chocolate': <String>['choc', 'o', 'late'],
  'vegetable': <String>['veg', 'e', 'ta', 'ble'],
  'business': <String>['busi', 'ness'],
  'isle': <String>['isle'],
  'science': <String>['sci', 'ence'],
  'quiet': <String>['qui', 'et'],
  'create': <String>['cre', 'ate'],
  'poem': <String>['po', 'em'],
  'queue': <String>['queue'],
  'people': <String>['peo', 'ple'],
  'motivate': <String>['mo', 'ti', 'vate'],
  'information': <String>['in', 'for', 'ma', 'tion'],
  'beautiful': <String>['beau', 'ti', 'ful'],
  'different': <String>['dif', 'fer', 'ent'],
  'important': <String>['im', 'por', 'tant'],
  'remember': <String>['re', 'mem', 'ber'],
  'computer': <String>['com', 'pu', 'ter'],
  'elephant': <String>['el', 'e', 'phant'],
  'umbrella': <String>['um', 'brel', 'la'],
  'hospital': <String>['hos', 'pi', 'tal'],
  'sandwich': <String>['sand', 'wich'],
  'camel': <String>['cam', 'el'],
  'family': <String>['fam', 'i', 'ly'],
  'orange': <String>['or', 'ange'],
  'water': <String>['wa', 'ter'],
  'little': <String>['lit', 'tle'],
};

class SyllableUnit {
  const SyllableUnit({
    required this.text,
    required this.type,
    required this.speakText,
  });

  /// Orthographic / teaching syllable (display).
  final String text;

  /// closed | open | vce | vowel_team | r_controlled | consonant_le | other
  final String type;

  /// TTS-friendly respelling for this syllable in isolation.
  final String speakText;
}

class SyllabifyResult {
  const SyllabifyResult({
    required this.word,
    required this.normalized,
    required this.syllables,
    required this.types,
    required this.speakTexts,
    required this.confidence,
    required this.strategy,
    required this.notes,
  });

  final String word;
  final String normalized;
  final List<String> syllables;
  final List<String> types;
  final List<String> speakTexts;
  final double confidence;
  final String strategy;
  final List<String> notes;

  String get display => syllables.join('-');

  List<SyllableUnit> get units {
    final List<SyllableUnit> out = <SyllableUnit>[];
    for (int i = 0; i < syllables.length; i++) {
      out.add(
        SyllableUnit(
          text: syllables[i],
          type: i < types.length ? types[i] : 'other',
          speakText: i < speakTexts.length ? speakTexts[i] : syllables[i],
        ),
      );
    }
    return out;
  }
}

String cleanEnglishWord(String word) =>
    word.replaceAll(RegExp(r'[^A-Za-z]'), '');

bool englishIsVowelAt(String w, int i) {
  if (i < 0 || i >= w.length) return false;
  final String ch = w[i];
  if (_kVowels.contains(ch)) {
    if (ch == 'u') {
      if (i > 0 && w[i - 1] == 'q') return false;
      if (i > 0 &&
          w[i - 1] == 'g' &&
          i + 1 < w.length &&
          _kVowels.contains(w[i + 1])) {
        return false;
      }
    }
    return true;
  }
  if (ch == 'y') {
    if (i == 0) return false;
    final String nxt = i + 1 < w.length ? w[i + 1] : '';
    if (nxt.isNotEmpty && _kVowels.contains(nxt)) return false;
    return true;
  }
  return false;
}

List<(int, int)> _vowelGroups(String w) {
  final int n = w.length;
  final List<bool> flags = <bool>[
    for (int i = 0; i < n; i++) englishIsVowelAt(w, i),
  ];
  if (n >= 3 &&
      flags[n - 1] &&
      w[n - 1] == 'e' &&
      !flags[n - 2] &&
      flags.take(n - 1).any((bool v) => v)) {
    flags[n - 1] = false;
  }
  final List<(int, int)> groups = <(int, int)>[];
  int i = 0;
  while (i < n) {
    if (!flags[i]) {
      i += 1;
      continue;
    }
    int j = i;
    while (j + 1 < n && flags[j + 1]) {
      j += 1;
    }
    final String run = w.substring(i, j + 1);
    if (run.length == 1 || _kTeams.contains(run)) {
      groups.add((i, j));
    } else {
      for (int k = i; k <= j; k++) {
        groups.add((k, k));
      }
    }
    i = j + 1;
  }
  return groups;
}

(int, String?) _cut(String c, int off) {
  if (c.isEmpty) return (off, 'rule:vv');
  if (c.length == 1) {
    if (c == 'x' || c == 'r') return (off + 1, null);
    return (off, 'vcv_single');
  }
  if (_kDigraphCons.contains(c)) return (off + c.length, null);
  if (c.length == 2) {
    if (c == 'qu') return (off + 1, null);
    if ('bcdfgkpt'.contains(c[0]) && 'lrwy'.contains(c[1])) {
      return (off + 1, 'vcv_blend');
    }
    return (off + 1, null);
  }
  for (int k = c.length; k > 0; k--) {
    if (k < c.length && _kLegalOnsets.contains(c.substring(c.length - k))) {
      return (off + (c.length - k), null);
    }
  }
  return (off + 1, 'cluster_fallback');
}

(List<String>, List<String>, double) _general(String w) {
  final List<(int, int)> groups = _vowelGroups(w);
  if (groups.length <= 1) {
    return (<String>[w], <String>[], 0);
  }
  final List<String> out = <String>[];
  final List<String> notes = <String>[];
  double pen = 0;
  int start = 0;
  for (int gi = 0; gi < groups.length - 1; gi++) {
    final (int, int) g1 = groups[gi];
    final (int, int) g2 = groups[gi + 1];
    final String cluster = w.substring(g1.$2 + 1, g2.$1);
    final (int cut, String? flag) = _cut(cluster, g1.$2 + 1);
    out.add(w.substring(start, cut));
    start = cut;
    if (flag != null) {
      notes.add(flag);
      pen += 0.12;
    }
  }
  out.add(w.substring(start));
  return (out.where((String s) => s.isNotEmpty).toList(), notes, pen);
}

bool _isCle(String w) =>
    w.length >= 5 &&
    w.endsWith('le') &&
    _kCons.contains(w[w.length - 3]) &&
    w.substring(0, w.length - 3).split('').any((String ch) => _kVowels.contains(ch));

(String, String) _splitCle(String w) {
  int runStart = w.length - 3;
  while (runStart - 1 >= 0 && _kCons.contains(w[runStart - 1])) {
    runStart -= 1;
  }
  final String run = w.substring(runStart, w.length - 2);
  int k = 1;
  for (int cand = run.length; cand > 0; cand--) {
    if (_kLegalOnsets.contains(run.substring(run.length - cand))) {
      k = cand;
      break;
    }
  }
  return (w.substring(0, w.length - 2 - k), w.substring(w.length - 2 - k));
}

(List<String>, List<String>, double) _splitWord(String w, {int depth = 0}) {
  final String low = w.toLowerCase();
  final List<String>? ex = _kExceptions[low];
  if (ex != null) {
    return (List<String>.of(ex), <String>['exception_lexicon'], 0);
  }

  if (_isCle(low)) {
    final (String stem, String last) = _splitCle(low);
    if (stem.isNotEmpty) {
      final (List<String> syl, List<String> notes, double pen) =
          _splitWord(stem, depth: depth + 1);
      return (syl + <String>[last], notes + <String>['rule:consonant_le'], pen);
    }
  }

  for (final String suf in _kClusterSuffixes) {
    if (low.endsWith(suf) && low.length - suf.length >= 2) {
      final String stem = low.substring(0, low.length - suf.length);
      final (List<String> syl, List<String> notes, double pen) =
          _splitWord(stem, depth: depth + 1);
      return (
        syl + <String>[suf],
        notes + <String>['rule:cluster_suffix'],
        pen,
      );
    }
  }

  if (depth == 0 && low.endsWith('ing') && low.length >= 5) {
    final String stem = low.substring(0, low.length - 3);
    final (List<String> syl, List<String> notes, double pen) =
        _splitWord(stem, depth: depth + 1);
    return (syl + <String>['ing'], notes + <String>['rule:suffix_ing'], pen);
  }
  if (depth == 0 && low.endsWith('ed') && low.length >= 4) {
    final String stem = low.substring(0, low.length - 2);
    final (List<String> syl, List<String> notes, double pen) =
        _splitWord(stem, depth: depth + 1);
    if (syl.isNotEmpty && 'td'.contains(syl.last[syl.last.length - 1])) {
      return (
        syl + <String>['ed'],
        notes + <String>['rule:suffix_ed_syllabic'],
        pen,
      );
    }
    if (syl.isEmpty) return (<String>[low], notes, pen);
    return (
      <String>[syl.first] +
          syl.sublist(1, syl.length - 1) +
          <String>['${syl.last}ed'],
      notes,
      pen,
    );
  }
  if (depth == 0 && low.endsWith('es') && low.length >= 4) {
    final String stem = low.substring(0, low.length - 2);
    final (List<String> syl, List<String> notes, double pen) =
        _splitWord(stem, depth: depth + 1);
    final bool syllabic = stem.endsWith('s') ||
        stem.endsWith('x') ||
        stem.endsWith('z') ||
        stem.endsWith('ch') ||
        stem.endsWith('sh') ||
        stem.endsWith('ss') ||
        (stem.isNotEmpty && 'cg'.contains(stem[stem.length - 1]));
    if (syllabic) {
      return (
        syl + <String>['es'],
        notes + <String>['rule:suffix_es_syllabic'],
        pen,
      );
    }
    if (syl.isEmpty) return (<String>[low], notes, pen);
    return (
      <String>[syl.first] +
          syl.sublist(1, syl.length - 1) +
          <String>['${syl.last}s'],
      notes,
      pen,
    );
  }

  for (final String p in _kPrefixes) {
    if (low.startsWith(p) && low.length - p.length >= 4) {
      final String rest = low.substring(p.length);
      if (rest.isEmpty || _kVowels.contains(rest[0])) continue;
      final (List<String> syl, List<String> notes, double pen) =
          _splitWord(rest, depth: depth + 1);
      final List<String> head = _general(p).$1;
      return (
        head + syl,
        notes + <String>['rule:prefix'],
        pen + 0.05,
      );
    }
  }

  return _general(low);
}

String syllableType(String syl) {
  final String s = syl.toLowerCase();
  if (RegExp(r'[aeiou]r$|[aeiou]r[^aeiouy]').hasMatch(s)) {
    return 'r_controlled';
  }
  if (s.length >= 3 && s.endsWith('le') && _kCons.contains(s[0])) {
    return 'consonant_le';
  }
  for (final String t in _kTeams) {
    if (s.contains(t)) return 'vowel_team';
  }
  if (s.length >= 3 && s.endsWith('e') && _kCons.contains(s[s.length - 2])) {
    return 'vce';
  }
  if (s.isNotEmpty && _kCons.contains(s[s.length - 1])) return 'closed';
  if (s.isNotEmpty &&
      (_kVowels.contains(s[s.length - 1]) || s[s.length - 1] == 'y')) {
    return 'open';
  }
  return 'other';
}

/// Respell an orthographic syllable so TTS says the teaching sound.
String phonicsSpeakText(String syllable, {String? type}) {
  final String s = syllable.trim().toLowerCase();
  if (s.isEmpty) return syllable;
  final String t = type ?? syllableType(s);

  if (s == 'tion' || s == 'sion' || s == 'cian') return 'shun';
  if (s == 'tious' || s == 'cious') return 'shus';
  if (s == 'tial' || s == 'cial') return 'shul';
  if (s == 'ture') return 'cher';
  if (s == 'sure') return 'zher';

  if (t == 'consonant_le' ||
      (s.length >= 3 && s.endsWith('le') && _kCons.contains(s[s.length - 3]))) {
    final String onset = s.substring(0, s.length - 2);
    // table → ta + ble → "bull"; apple → ap + ple → "pull"
    return '${onset}ull';
  }

  if (t == 'vce' && s.length >= 3 && s.endsWith('e')) {
    final String nucleus = s[s.length - 3];
    final String onset = s.substring(0, s.length - 3);
    final String coda = s[s.length - 2];
    final String long = switch (nucleus) {
      'a' => 'ay',
      'e' => 'ee',
      'i' => 'eye',
      'o' => 'oh',
      'u' => 'yoo',
      _ => nucleus,
    };
    return '$onset$long$coda';
  }

  if (t == 'open' && s.length <= 3) {
    int v = -1;
    for (int i = s.length - 1; i >= 0; i--) {
      if ('aeiouy'.contains(s[i])) {
        v = i;
        break;
      }
    }
    if (v >= 0) {
      final String onset = s.substring(0, v);
      final String long = switch (s[v]) {
        'a' => 'ay',
        'e' => 'ee',
        'i' || 'y' => 'ee',
        'o' => 'oh',
        'u' => 'oo',
        _ => s[v],
      };
      return '$onset$long';
    }
  }

  if (t == 'r_controlled') {
    if (s.endsWith('ar')) return '${s.substring(0, s.length - 2)}ar';
    if (s.endsWith('or')) return '${s.substring(0, s.length - 2)}or';
    if (s.endsWith('er') || s.endsWith('ir') || s.endsWith('ur')) {
      return '${s.substring(0, s.length - 2)}er';
    }
  }

  // Closed / default: keep orthography; most engines handle CVC fine.
  return s;
}

SyllabifyResult syllabifyEnglish(String word) {
  final String original = word;
  final String w = cleanEnglishWord(word).toLowerCase();
  if (w.isEmpty) {
    return SyllabifyResult(
      word: original,
      normalized: '',
      syllables: const <String>[],
      types: const <String>[],
      speakTexts: const <String>[],
      confidence: 0,
      strategy: 'empty',
      notes: const <String>['empty'],
    );
  }
  final (List<String> syl, List<String> notes, double pen) = _splitWord(w);
  final double confidence = (0.97 - pen).clamp(0.30, 0.99);
  final List<String> types = syl.map(syllableType).toList(growable: false);
  final List<String> speak = <String>[
    for (int i = 0; i < syl.length; i++)
      phonicsSpeakText(syl[i], type: types[i]),
  ];
  String strategy = 'orthographic_rule';
  if (notes.contains('exception_lexicon')) {
    strategy = 'exception_lexicon';
  } else if (notes.any((String n) => n.startsWith('rule:'))) {
    strategy = 'morphology_rule';
  }
  return SyllabifyResult(
    word: original,
    normalized: w,
    syllables: syl,
    types: types,
    speakTexts: speak,
    confidence: double.parse(confidence.toStringAsFixed(2)),
    strategy: strategy,
    notes: notes,
  );
}

/// Display / teaching syllable list (replaces the old heuristic splitter).
List<String> splitEnglishSyllables(String raw) {
  final SyllabifyResult r = syllabifyEnglish(raw);
  if (r.syllables.isEmpty) {
    final String w = cleanEnglishWord(raw).toLowerCase();
    return w.isEmpty ? const <String>[] : <String>[w];
  }
  return r.syllables;
}
