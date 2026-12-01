/// Local morphology helpers: syllable/phonics blocks, roots/affixes, etymology hints.

import 'english_syllabify.dart';

export 'english_syllabify.dart'
    show
        SyllabifyResult,
        SyllableUnit,
        phonicsSpeakText,
        syllabifyEnglish,
        splitEnglishSyllables,
        syllableType,
        cleanEnglishWord,
        englishIsVowelAt;

class PhonicsSegment {
  const PhonicsSegment({
    required this.text,
    required this.kind,
    required this.colorIndex,
  });

  final String text;
  /// `onset` | `vowel` | `coda` | `syllable`
  final String kind;
  final int colorIndex;
}

class AffixHit {
  const AffixHit({
    required this.part,
    required this.kind,
    required this.meaningCn,
    required this.examples,
  });

  final String part;
  /// `prefix` | `root` | `suffix`
  final String kind;
  final String meaningCn;
  final List<String> examples;
}

class MorphologyInsight {
  const MorphologyInsight({
    required this.segments,
    required this.affixes,
    required this.etymologyHintCn,
  });

  final List<PhonicsSegment> segments;
  final List<AffixHit> affixes;
  final String etymologyHintCn;
}

const List<int> kPhonicsPalette = <int>[
  0xFFDBEAFE, // blue
  0xFFDCFCE7, // green
  0xFFFEF3C7, // amber
  0xFFFCE7F3, // pink
  0xFFE0E7FF, // indigo
  0xFFFFEDD5, // orange
];

List<PhonicsSegment> buildPhonicsSegments(String raw) {
  final List<String> syllables = splitEnglishSyllables(raw);
  final List<PhonicsSegment> out = <PhonicsSegment>[];
  for (int i = 0; i < syllables.length; i++) {
    final String syl = syllables[i];
    final int color = i % kPhonicsPalette.length;
    // Further tint vowel nucleus inside long syllables.
    final Match? vowel = RegExp(r"[aeiouy]+", caseSensitive: false).firstMatch(syl);
    if (vowel == null || syl.length <= 2) {
      out.add(PhonicsSegment(text: syl, kind: 'syllable', colorIndex: color));
      continue;
    }
    final int vs = vowel.start;
    final int ve = vowel.end;
    if (vs > 0) {
      out.add(
        PhonicsSegment(
          text: syl.substring(0, vs),
          kind: 'onset',
          colorIndex: color,
        ),
      );
    }
    out.add(
      PhonicsSegment(
        text: syl.substring(vs, ve),
        kind: 'vowel',
        colorIndex: color,
      ),
    );
    if (ve < syl.length) {
      out.add(
        PhonicsSegment(
          text: syl.substring(ve),
          kind: 'coda',
          colorIndex: color,
        ),
      );
    }
  }
  return out;
}

List<AffixHit> matchRootsAndAffixes(String raw) {
  final String word = raw.trim().toLowerCase().replaceAll(RegExp(r"[^a-z']"), '');
  if (word.length < 3) {
    return const <AffixHit>[];
  }
  final List<AffixHit> hits = <AffixHit>[];
  final Set<String> seen = <String>{};

  void add(AffixHit hit) {
    final String key = '${hit.kind}:${hit.part}';
    if (seen.add(key)) {
      hits.add(hit);
    }
  }

  for (final MapEntry<String, String> e in _kPrefixes.entries) {
    if (word.startsWith(e.key) && word.length - e.key.length >= 2) {
      add(
        AffixHit(
          part: e.key,
          kind: 'prefix',
          meaningCn: e.value,
          examples: _examplesFor(e.key),
        ),
      );
    }
  }
  for (final MapEntry<String, String> e in _kSuffixes.entries) {
    if (word.endsWith(e.key) && word.length - e.key.length >= 2) {
      add(
        AffixHit(
          part: e.key,
          kind: 'suffix',
          meaningCn: e.value,
          examples: _examplesFor(e.key),
        ),
      );
    }
  }
  for (final MapEntry<String, String> e in _kRoots.entries) {
    if (word.contains(e.key) && e.key.length >= 3) {
      add(
        AffixHit(
          part: e.key,
          kind: 'root',
          meaningCn: e.value,
          examples: _examplesFor(e.key),
        ),
      );
    }
  }
  // Prefer longer / more informative hits first.
  hits.sort((AffixHit a, AffixHit b) => b.part.length.compareTo(a.part.length));
  return hits.take(6).toList(growable: false);
}

String localEtymologyHint(String raw, List<AffixHit> affixes) {
  final String word = raw.trim().toLowerCase();
  final String? known = _kEtymologyHints[word];
  if (known != null && known.isNotEmpty) {
    return known;
  }
  if (affixes.isEmpty) {
    return '暂无内置溯源；收藏后可用 AI 生成词源简述。';
  }
  final List<String> bits = affixes
      .map((AffixHit a) {
        final String label = switch (a.kind) {
          'prefix' => '前缀',
          'suffix' => '后缀',
          _ => '词根',
        };
        return '$label ${a.part}（${a.meaningCn}）';
      })
      .toList(growable: false);
  return '构词提示：${bits.join('；')}。完整词源可在 AI 词卡中生成。';
}

MorphologyInsight analyzeWordMorphology(String raw) {
  final List<PhonicsSegment> segments = buildPhonicsSegments(raw);
  final List<AffixHit> affixes = matchRootsAndAffixes(raw);
  return MorphologyInsight(
    segments: segments,
    affixes: affixes,
    etymologyHintCn: localEtymologyHint(raw, affixes),
  );
}

/// Confusable / near-miss pairs for contrast cards (lemma → foil lemmas).
class ConfusablePair {
  const ConfusablePair({
    required this.foil,
    required this.hintCn,
  });

  final String foil;
  final String hintCn;
}

List<ConfusablePair> confusablePairsFor(String raw) {
  final String word = raw.trim().toLowerCase().replaceAll(RegExp(r"[^a-z']"), '');
  if (word.isEmpty) return const <ConfusablePair>[];
  final List<ConfusablePair>? direct = _kConfusables[word];
  if (direct != null && direct.isNotEmpty) {
    return direct;
  }
  return const <ConfusablePair>[];
}

/// Natural-phonics coach steps: each syllable then the whole word.
class PhonicsGuideStep {
  const PhonicsGuideStep({
    required this.text,
    required this.labelCn,
    required this.isWholeWord,
    String? speakText,
  }) : speakText = speakText ?? text;

  /// Display orthography for the step.
  final String text;

  /// TTS utterance (may be a respelling of [text]).
  final String speakText;
  final String labelCn;
  final bool isWholeWord;
}

List<PhonicsGuideStep> buildPhonicsGuideSteps(String raw) {
  final String word = raw.trim();
  if (word.isEmpty) return const <PhonicsGuideStep>[];
  final SyllabifyResult result = syllabifyEnglish(word);
  final List<SyllableUnit> units = result.units;
  final List<PhonicsGuideStep> steps = <PhonicsGuideStep>[];
  for (int i = 0; i < units.length; i++) {
    steps.add(
      PhonicsGuideStep(
        text: units[i].text,
        speakText: units[i].speakText,
        labelCn: units.length == 1
            ? '整词拼读'
            : '第 ${i + 1} 拍 · ${units[i].type} · 按自然拼读读出',
        isWholeWord: false,
      ),
    );
  }
  if (units.length > 1) {
    steps.add(
      PhonicsGuideStep(
        text: word,
        speakText: word,
        labelCn: '连起来 · 读完整单词',
        isWholeWord: true,
      ),
    );
  }
  return steps;
}

bool isVowelLetter(String ch, {String? prev}) {
  final String c = ch.toLowerCase();
  if (c.length != 1) return false;
  // Match teaching colouring: y after a letter counts as vowel.
  if (c == 'y') return prev != null && prev.isNotEmpty;
  return englishIsVowelAt(c, 0);
}

List<String> _examplesFor(String part) =>
    _kExamples[part] ?? const <String>[];

const Map<String, String> _kPrefixes = <String, String>{
  'anti': '反对 / 抗',
  'auto': '自己 / 自动',
  'bi': '二 / 双',
  'co': '共同',
  'de': '向下 / 除去',
  'dis': '不 / 相反',
  'en': '使… / 进入',
  'ex': '出 / 前',
  'fore': '预先 / 前面',
  'il': '不',
  'im': '不 / 进入',
  'in': '不 / 进入',
  'inter': '之间',
  'micro': '微',
  'mis': '错误',
  'multi': '多',
  'non': '非',
  'over': '过度 / 在上',
  'pre': '预先',
  'pro': '向前 / 支持',
  're': '再 / 回',
  'semi': '半',
  'sub': '下 / 次',
  'super': '超',
  'tele': '远',
  'trans': '穿越 / 转变',
  'tri': '三',
  'un': '不 / 解开',
  'under': '不足 / 在下',
};

const Map<String, String> _kSuffixes = <String, String>{
  'able': '能够…的',
  'ible': '能够…的',
  'al': '…的 / 相关',
  'ance': '状态 / 行为',
  'ence': '状态 / 行为',
  'er': '人 / 更',
  'or': '人 / 物',
  'ful': '充满…的',
  'ic': '…的',
  'ical': '…的',
  'ing': '进行 / …的',
  'ion': '行为 / 状态',
  'tion': '行为 / 状态',
  'sion': '行为 / 状态',
  'ism': '主义 / 特征',
  'ist': '从事…的人',
  'ity': '性质',
  'ive': '有…倾向',
  'ize': '使…化',
  'ise': '使…化',
  'less': '没有…的',
  'ly': '以…方式',
  'ment': '行为 / 结果',
  'ness': '性质 / 状态',
  'ous': '充满…的',
  'ship': '身份 / 关系',
  'ward': '朝向',
};

const Map<String, String> _kRoots = <String, String>{
  'aud': '听',
  'bio': '生命',
  'chron': '时间',
  'dict': '说',
  'duc': '引导',
  'duct': '引导',
  'form': '形状',
  'geo': '地球',
  'graph': '写 / 画',
  'hydr': '水',
  'ject': '投掷',
  'log': '说 / 学',
  'meter': '测量',
  'mob': '动',
  'morph': '形态',
  'mot': '动',
  'mov': '动',
  'path': '感受 / 疾病',
  'phil': '爱',
  'phon': '声音',
  'port': '搬运',
  'press': '压',
  'rupt': '断',
  'scrib': '写',
  'script': '写',
  'sens': '感觉',
  'sent': '感觉',
  'spect': '看',
  'struct': '建造',
  'tele': '远',
  'therm': '热',
  'tract': '拉',
  'vent': '来',
  'vert': '转',
  'vis': '看',
  'vid': '看',
  'voc': '声音 / 召唤',
};

const Map<String, List<String>> _kExamples = <String, List<String>>{
  're': <String>['rewrite', 'return', 'review'],
  'un': <String>['unhappy', 'unlock', 'unfair'],
  'pre': <String>['preview', 'prepare', 'predict'],
  'dis': <String>['dislike', 'disagree', 'discover'],
  'tion': <String>['action', 'nation', 'education'],
  'ate': <String>['create', 'activate', 'motivate'],
  'ment': <String>['movement', 'development'],
  'able': <String>['readable', 'comfortable'],
  'spect': <String>['inspect', 'respect', 'spectacle'],
  'port': <String>['import', 'export', 'transport'],
  'struct': <String>['construct', 'structure'],
  'graph': <String>['photograph', 'autograph'],
  'phon': <String>['telephone', 'phonics'],
  'bio': <String>['biology', 'biography'],
  'dict': <String>['predict', 'dictionary'],
  'vis': <String>['visible', 'vision', 'visit'],
  'mot': <String>['motion', 'motor', 'motivate'],
  'mov': <String>['move', 'movement', 'remove'],
  'mob': <String>['mobile', 'automobile'],
};

const Map<String, String> _kEtymologyHints = <String, String>{
  'motivate':
      'mot = 动（move），-ate = 使…… → 使行动起来、超越惰性 → 激励；激发积极性。',
  'motivation': 'motivate「激励」+ -ion「行为/状态」→ 动机；积极性。',
  'education': '来自拉丁 educare「引导出来」：e-/ex-（出）+ duc（引导）。',
  'telephone': '希腊 tele「远」+ phone「声音」：远距离传声。',
  'biology': '希腊 bios「生命」+ -logy「学问」。',
  'transport': '拉丁 trans「穿越」+ portare「搬运」。',
  'inspect': '拉丁 in「向内」+ specere「看」：仔细查看。',
  'predict': '拉丁 prae「预先」+ dicere「说」：预先说出。',
  'photograph': '希腊 phos「光」+ graphein「写/画」。',
  'dictionary': '拉丁 dictio「词语 / 说话」相关，后指词典。',
  'structure': '拉丁 struere「建造」派生。',
  'wonderful': 'wonder「惊奇」+ -ful「充满…的」。',
};

/// One natural-phonics rule row for the 拼读 tab (design 04).
class NaturalPhonicsRule {
  const NaturalPhonicsRule({
    required this.grapheme,
    required this.tipCn,
    this.phoneme = '',
    this.examples = const <String>[],
    this.magicE = false,
    this.colorIndex = 0,
  });

  final String grapheme;
  final String tipCn;
  /// IPA-ish hint shown beside the tip, e.g. `/oʊ/`.
  final String phoneme;
  final List<String> examples;
  final bool magicE;
  final int colorIndex;
}

String _vowelPhonemeHint(String syl, {required bool magicE}) {
  final String s = syl.toLowerCase();
  if (magicE) {
    if (s.contains('a')) return '/eɪ/';
    if (s.contains('i') || s.contains('y')) return '/aɪ/';
    if (s.contains('o')) return '/oʊ/';
    if (s.contains('u')) return '/juː/';
    if (s.contains('e')) return '/iː/';
  }
  if (s.contains('ou') || s.contains('ow')) return '/aʊ/';
  if (s.contains('oi') || s.contains('oy')) return '/ɔɪ/';
  if (s.contains('ai') || s.contains('ay')) return '/eɪ/';
  if (s.contains('ee') || s.contains('ea')) return '/iː/';
  if (s.contains('oo')) return '/uː/';
  if (s.contains('oa')) return '/oʊ/';
  if (RegExp(r'o$').hasMatch(s) || s == 'mo' || s.contains('oʊ')) {
    return '/oʊ/';
  }
  final Match? m = RegExp(r'[aeiouy]+').firstMatch(s);
  if (m == null) return '';
  return switch (m.group(0)) {
    'a' => '/æ/',
    'e' || 'i' => '/ɪ/',
    'o' => '/ɒ/',
    'u' => '/ʌ/',
    'y' => '/ɪ/',
    _ => '/ə/',
  };
}

/// Build design-aligned 自然拼读规则 rows from syllable chunks.
List<NaturalPhonicsRule> buildNaturalPhonicsRules(String raw) {
  final String word = raw.trim().toLowerCase();
  if (word.isEmpty) return const <NaturalPhonicsRule>[];
  final List<String> syllables = splitEnglishSyllables(word);
  final bool hasMagicE = RegExp(r'[aeiou][^aeiou]e$', caseSensitive: false)
      .hasMatch(word.replaceAll(RegExp(r'[^a-z]'), ''));
  final List<NaturalPhonicsRule> rows = <NaturalPhonicsRule>[];
  for (int i = 0; i < syllables.length; i++) {
    final String syl = syllables[i];
    final bool sylMagic = hasMagicE && i == syllables.length - 1;
    final String phoneme = _vowelPhonemeHint(syl, magicE: sylMagic);
    String tip;
    List<String> examples;
    if (sylMagic) {
      tip = 'magic e 使元音发长音';
      examples = const <String>['make', 'time', 'home'];
    } else if (RegExp(r'[aeiou]{2}', caseSensitive: false).hasMatch(syl)) {
      tip = '双元音连读 · 一口滑过去';
      examples = const <String>['boat', 'rain', 'read'];
    } else if (RegExp(r'^[aeiou]', caseSensitive: false).hasMatch(syl) ||
        syl.length <= 2) {
      tip = phoneme.isEmpty
          ? '开音节元音 · 读字母名音感'
          : '开音节 · 接近 $phoneme';
      examples = const <String>['go', 'home', 'those'];
    } else {
      tip = phoneme.isEmpty
          ? '辅音起音 · 清脆咬住再进元音'
          : '辅音 + 元音核 $phoneme';
      examples = const <String>['action', 'nation', 'city'];
    }
    rows.add(
      NaturalPhonicsRule(
        grapheme: syl,
        tipCn: tip,
        phoneme: phoneme,
        examples: examples,
        magicE: sylMagic,
        colorIndex: i,
      ),
    );
  }
  return rows;
}

String? naturalPhonicsRuleNote(String raw) {
  final String word = raw.trim().toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
  if (word.isEmpty) return null;
  if (RegExp(r'[aeiou][^aeiou]e$').hasMatch(word)) {
    return 'Magic e 规则：词尾 e 不发音，使前面的元音发长音。';
  }
  if (word.contains('tion') || word.contains('sion')) {
    return 'tion / sion 常读作 /ʃən/，重音一般在前面音节。';
  }
  return null;
}

const Map<String, List<ConfusablePair>> _kConfusables =
    <String, List<ConfusablePair>>{
  'affect': <ConfusablePair>[
    ConfusablePair(foil: 'effect', hintCn: 'affect 多为动词「影响」；effect 多为名词「效果」'),
  ],
  'effect': <ConfusablePair>[
    ConfusablePair(foil: 'affect', hintCn: 'effect 多为名词；affect 多为动词'),
  ],
  'accept': <ConfusablePair>[
    ConfusablePair(foil: 'except', hintCn: 'accept「接受」；except「除了」'),
  ],
  'except': <ConfusablePair>[
    ConfusablePair(foil: 'accept', hintCn: 'except「除了」；accept「接受」'),
  ],
  'advice': <ConfusablePair>[
    ConfusablePair(foil: 'advise', hintCn: 'advice 名词；advise 动词'),
  ],
  'advise': <ConfusablePair>[
    ConfusablePair(foil: 'advice', hintCn: 'advise 动词；advice 名词'),
  ],
  'principal': <ConfusablePair>[
    ConfusablePair(foil: 'principle', hintCn: 'principal「校长/主要的」；principle「原则」'),
  ],
  'principle': <ConfusablePair>[
    ConfusablePair(foil: 'principal', hintCn: 'principle「原则」；principal「校长/主要的」'),
  ],
  'stationary': <ConfusablePair>[
    ConfusablePair(foil: 'stationery', hintCn: 'stationary「静止的」；stationery「文具」'),
  ],
  'stationery': <ConfusablePair>[
    ConfusablePair(foil: 'stationary', hintCn: 'stationery「文具」；stationary「静止的」'),
  ],
  'complement': <ConfusablePair>[
    ConfusablePair(foil: 'compliment', hintCn: 'complement「补足」；compliment「称赞」'),
  ],
  'compliment': <ConfusablePair>[
    ConfusablePair(foil: 'complement', hintCn: 'compliment「称赞」；complement「补足」'),
  ],
  'desert': <ConfusablePair>[
    ConfusablePair(foil: 'dessert', hintCn: 'desert「沙漠/抛弃」；dessert「甜点」'),
  ],
  'dessert': <ConfusablePair>[
    ConfusablePair(foil: 'desert', hintCn: 'dessert「甜点」；desert「沙漠」'),
  ],
  'lose': <ConfusablePair>[
    ConfusablePair(foil: 'loose', hintCn: 'lose「丢失」；loose「松的」'),
  ],
  'loose': <ConfusablePair>[
    ConfusablePair(foil: 'lose', hintCn: 'loose「松的」；lose「丢失」'),
  ],
  'quite': <ConfusablePair>[
    ConfusablePair(foil: 'quiet', hintCn: 'quite「相当」；quiet「安静」'),
  ],
  'quiet': <ConfusablePair>[
    ConfusablePair(foil: 'quite', hintCn: 'quiet「安静」；quite「相当」'),
  ],
  'then': <ConfusablePair>[
    ConfusablePair(foil: 'than', hintCn: 'then「然后」；than「比」'),
  ],
  'than': <ConfusablePair>[
    ConfusablePair(foil: 'then', hintCn: 'than「比」；then「然后」'),
  ],
  'weather': <ConfusablePair>[
    ConfusablePair(foil: 'whether', hintCn: 'weather「天气」；whether「是否」'),
  ],
  'whether': <ConfusablePair>[
    ConfusablePair(foil: 'weather', hintCn: 'whether「是否」；weather「天气」'),
  ],
  'ensure': <ConfusablePair>[
    ConfusablePair(foil: 'insure', hintCn: 'ensure「确保」；insure「投保」'),
  ],
  'insure': <ConfusablePair>[
    ConfusablePair(foil: 'ensure', hintCn: 'insure「投保」；ensure「确保」'),
  ],
};
