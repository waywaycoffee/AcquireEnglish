/// 单词 → 需要示范的音素（最多 2 个）。
///
/// 只做"拼写 → 音素"的启发式判断，供发音纠错处插音素卡用：
/// 命中就返回该词最值得示范的音（如 think → /θ/），没命中返回空列表。
/// 宁可漏判也不要错判——错判会让孩子看着 /æ/ 的唇形读 cake。
///
/// 优先级（摩擦音先于近音，因为摩擦音最容易错、也最难靠开口度表达）：
/// th → sh → ch → f/ph → v → l → r → w → æ → iː → uː
library;

/// 浊 th 的常见词。含 th 但不在表内的按清音 /θ/ 处理。
const Set<String> _voicedTh = <String>{
  'the',
  'this',
  'that',
  'these',
  'those',
  'then',
  'than',
  'them',
  'there',
  'their',
  'they',
  'though',
  'thus',
  'other',
  'another',
  'brother',
  'mother',
  'father',
  'weather',
  'together',
  'bother',
  'either',
  'neither',
  'gather',
  'rather',
  'feather',
  'leather',
  'breathe',
  'smooth',
  'clothes',
  'northern',
  'southern',
  'worthy',
};

/// /ʊ/ 的 oo 词，用来把 look / book 这类从 /uː/ 里摘出去。
const Set<String> _shortOo = <String>{
  'book',
  'look',
  'cook',
  'good',
  'foot',
  'wood',
  'wool',
  'stood',
  'hood',
  'took',
  'shook',
  'cookie',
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
  final List<String> hits = <String>[];

  // /θ/ 与 /ð/：同一个拼写，靠词表分辨清浊。
  if (w.contains('th')) {
    hits.add(_voicedTh.contains(w) ? '/ð/' : '/θ/');
  }
  if (w.contains('sh')) {
    hits.add('/ʃ/');
  }
  if (w.contains('ch') || w.contains('tch')) {
    hits.add('/tʃ/');
  }
  if (w.contains('ph') || w.startsWith('f') || w.contains('ff')) {
    hits.add('/f/');
  }
  if (w.contains('v')) {
    hits.add('/v/');
  }
  if (w.contains('ll') || w.startsWith('l')) {
    hits.add('/l/');
  }
  if (w.startsWith('r') || w.contains('rr')) {
    hits.add('/r/');
  }
  if (w.startsWith('w')) {
    hits.add('/w/');
  }
  if (_isShortA(w)) {
    hits.add('/æ/');
  }
  if (w.contains('ee')) {
    hits.add('/iː/');
  }
  if (w.contains('oo') && !_shortOo.contains(w)) {
    hits.add('/uː/');
  }

  return hits.take(2).toList(growable: false);
}

/// 单音节、只含一个元音字母、且元音是 a 的词才算短 /æ/（cat / map / black）。
///
/// 排除：含 r 的（car / park）、结尾带不发音 e 的（cake / name）、多音节（banana）。
bool _isShortA(String w) {
  if (w.length < 3 || !w.contains('a')) {
    return false;
  }
  if (w.contains('r')) {
    return false;
  }
  if (w.endsWith('e')) {
    return false;
  }
  final int vowels = RegExp('[aeiou]').allMatches(w).length;
  return vowels == 1;
}
