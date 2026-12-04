/// 单词 → 需要示范的音素（最多 2 个）。
///
/// 只做"拼写 → 音素"的启发式判断，供发音纠错处插音素卡用：
/// 命中就返回该词最值得示范的音（如 think → /θ/），没命中返回空列表。
/// 宁可漏判也不要错判——错判会让孩子看着 /æ/ 的唇形读 cake。
///
/// 优先级（摩擦音先于近音，因为摩擦音最容易错、也最难靠开口度表达）：
/// th → sh → ch → f/ph → v → l → r → w → æ → iː → uː
///
/// 例外全部走显式表：英语拼写与读音的对应关系太松，"规则再加规则"会把
/// 误判藏在更深的地方。表里没有的词按主规则走，宁可漏判。
library;

/// 词典查表钩子：由 App 启动时（或测试里）注入，纯 Dart 环境保持 null。
///
/// 查不到返回 null，[phonemesForWord] 回落到下面的拼写规则。
List<String>? Function(String word)? phonemeLexiconLookup;

/// 浊 th。含 th 但不在表内的按清音 /θ/ 处理。
const Set<String> _voicedTh = <String>{
  'the', 'this', 'that', 'these', 'those', 'then', 'than', 'them', 'there',
  'their', 'they', 'thee', 'thy', 'thou', 'though', 'thus', 'other', 'others',
  'another', 'otherwise', 'brother', 'mother', 'father', 'weather', 'together',
  'bother', 'either', 'neither', 'gather', 'rather', 'feather', 'leather',
  'breathe', 'bathe', 'loathe', 'sheathe', 'writhe', 'soothe', 'clothe',
  'smooth', 'clothes', 'northern', 'southern', 'worthy', 'rhythm', 'algorithm',
  // with 系列按美音读 /ð/（英音 /θ/ 也有），教材以美音为主，这里统一给浊音。
  'with', 'without', 'within', 'withdraw', 'withdrew',
};

/// th 在这里不发 /θ/ /ð/：sweetheart 的 th 属 heart，asthma 的 th 不发音。
const Set<String> _thNotDental = <String>{'sweetheart', 'asthma', 'isthmus'};

/// oo 读短 /ʊ/ 或 /ʌ/ 的词干，含派生形（looking / books / goodness）。
const List<String> _shortOoStems = <String>[
  'look', 'book', 'cook', 'good', 'foot', 'wood', 'wool', 'stood', 'hood',
  'took', 'shook', 'hook', 'brook', 'crook',
  // mushroom 的 oo 读 /ʊ/（/ˈmʌʃrʊm/），不是 /uː/。
  'mushroom',
  'blood', 'flood',
];

/// ch 读 /k/ 的词。
const Set<String> _chAsK = <String>{
  'school', 'schools', 'schedule', 'scheme', 'stomach', 'stomachs', 'character',
  'characters', 'chemical', 'chemistry', 'christmas', 'chaos', 'echo', 'ache',
  'headache', 'stomachache', 'architect', 'chorus', 'chrome', 'mechanic',
  'mechanical', 'technical', 'technique', 'technology', 'anchor', 'monarch',
  'cholesterol', 'choir', 'choirs', 'chord', 'chords', 'epoch', 'lichen',
};

/// ch 读 /ʃ/ 的词（借词）。
const Set<String> _chAsSh = <String>{
  'champagne', 'chef', 'machine', 'machines', 'brochure', 'chute', 'chic',
  'charade', 'chauffeur', 'parachute', 'mustache', 'chefs',
};

/// 以 ache 结尾、ch 不发音的词里，cache / mustache 不适用。
bool _isSilentChAche(String w) {
  if (!w.endsWith('ache') && !w.endsWith('aches')) {
    return false;
  }
  return w != 'cache' && w != 'caches' && !_chAsSh.contains(w);
}

/// l 不发音的词。
const Set<String> _silentL = <String>{
  'talk', 'talks', 'talked', 'talking', 'walk', 'walks', 'walked', 'walking',
  'chalk', 'half', 'halves', 'calf', 'calves', 'calm', 'palm', 'salmon',
  'could', 'should', 'would', 'yolk', 'folk', 'alms',
};

/// w 不发音的词（wr 开头另用规则）。
const Set<String> _silentW = <String>{
  'who', 'whose', 'whom', 'whole', 'two', 'sword', 'answer', 'answers',
  'answered', 'answering', 'whore', 'whores',
};

/// ee 读短音的词。
const Set<String> _shortEe = <String>{
  'been', 'coffee', 'coffees', 'toffee', 'committee', 'committees',
};

/// 有 a 但读 /ɒ/ /ɔː/ 的高频词，挡在 /æ/ 判定之外。
const Set<String> _notShortA = <String>{
  'was', 'want', 'wants', 'wanted', 'wanting', 'wash', 'watch', 'watches',
  'watched', 'watching', 'water', 'walk', 'wall', 'walls', 'war', 'warm',
  'warn', 'award', 'away', 'always', 'almost', 'also', 'all', 'call', 'calls',
  'fall', 'falls', 'hall', 'small', 'talk', 'ball', 'tall', 'salt', 'false',
  'alter', 'although', 'wallet', 'swallow', 'quality', 'quantity', 'wasp',
  'swan', 'yacht', 'father', 'rather', 'after', 'answer', 'banana', 'camera',
  'animal', 'family', 'again', 'against', 'orange', 'saw', 'draw', 'law',
};

/// 返回该单词需要示范的音素写法，全部取自现有 12 音资产；无命中返回空列表。
///
/// 返回顺序即教学顺序，最多 2 个。
List<String> phonemesForWord(String word) {
  final String w = word
      .toLowerCase()
      .replaceAll(RegExp("[^a-z']"), '')
      .replaceAll("'", '');
  if (w.isEmpty) {
    return const <String>[];
  }
  // 词典优先：CMUdict 生成的表里已算好，命中直接返回，不打规则补丁。
  final List<String>? fromLexicon = phonemeLexiconLookup?.call(w);
  if (fromLexicon != null) {
    return fromLexicon;
  }

  // of 的 f 读 /v/，是最容易读错的高频词，单独处理。
  if (w == 'of') {
    return const <String>['/v/'];
  }
  final List<String> hits = <String>[];

  // /θ/ 与 /ð/：同一个拼写，靠词表分辨清浊。
  if (w.contains('th') && !_thNotDental.contains(w)) {
    hits.add(_voicedTh.contains(w) ? '/ð/' : '/θ/');
  }
  // chef / champagne 这类借词 ch 读 /ʃ/，与 sh 同音。
  if (w.contains('sh') || _chAsSh.contains(w)) {
    hits.add('/ʃ/');
  }
  if ((w.contains('ch') || w.contains('tch')) &&
      !_chAsK.contains(w) &&
      !_chAsSh.contains(w) &&
      !_isSilentChAche(w) &&
      w != 'cache' &&
      w != 'caches' &&
      !w.contains('sch')) {
    hits.add('/tʃ/');
  }
  if (w.contains('ph') || w.startsWith('f') || w.contains('ff')) {
    hits.add('/f/');
  }
  if (w.contains('v')) {
    hits.add('/v/');
  }
  if ((w.contains('ll') || w.startsWith('l')) && !_silentL.contains(w)) {
    hits.add('/l/');
  }
  if ((w.startsWith('r') || w.contains('rr')) && w != 'iron') {
    hits.add('/r/');
  }
  if (w.startsWith('w') && !w.startsWith('wr') && !_silentW.contains(w)) {
    hits.add('/w/');
  }
  if (_isShortA(w)) {
    hits.add('/æ/');
  }
  if (w.contains('ee') && !w.contains('eer')) {
    if (!_shortEe.contains(w)) hits.add('/iː/');
  }
  if (w.contains('oo') &&
      !w.contains('oor') &&
      !_shortOoStems.any(w.contains) &&
      w != 'brooch' &&
      w != 'brooches') {
    hits.add('/uː/');
  }

  return hits.take(2).toList(growable: false);
}


/// 单音节、唯一元音是 a 的词才算短 /æ/（cat / map / black）。
///
/// 排除：含 r（car）、以 e 结尾的开音节（cake）、y 结尾（play / baby，y 计作元音）、
/// w 结尾（saw）、ll/alk/alm/alf（all / talk / calm / half）、wa 开头（want / wash）。
bool _isShortA(String w) {
  if (w.length < 3 || !w.contains('a')) {
    return false;
  }
  if (_notShortA.contains(w)) {
    return false;
  }
  if (w.contains('r') ||
      w.contains('ll') ||
      w.contains('alk') ||
      w.contains('alm') ||
      w.contains('alf') ||
      w.contains('aw')) {
    return false;
  }
  if (w.endsWith('e') || w.endsWith('y') || w.endsWith('w')) {
    return false;
  }
  if (w.startsWith('wa') && w != 'wax' && w != 'wag' && w != 'wack') {
    return false;
  }
  // y 也算元音，否则 baby / city 这类会被当成单音节。
  final int vowels = RegExp('[aeiouy]').allMatches(w).length;
  return vowels == 1;
}
