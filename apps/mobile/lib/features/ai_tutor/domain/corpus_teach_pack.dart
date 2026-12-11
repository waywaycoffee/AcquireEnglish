/// 把统一检索返回的语料包格式化成可直接展示的讲解文本。
///
/// 仅在后端 `matched=true` 时返回非空文本；未命中返回 `null`，
/// 由调用方继续走 LLM 兜底。呈现遵循合同 §5.2：只出锚点卡 / 语料卡，
/// 不把整段媒体塞进气泡。
library;

/// 从英文上下句中抽可作锚点的词（长度 ≥3，去重，取前 [limit] 个）。
List<String> extractAtoms(String excerpt, {int limit = 4}) {
  final RegExp token = RegExp("[a-zA-Z']+");
  final List<String> out = <String>[];
  final Set<String> seen = <String>{};
  for (final RegExpMatch m in token.allMatches(excerpt)) {
    final String word = m.group(0)!.toLowerCase();
    if (word.length < 3 || seen.contains(word)) continue;
    seen.add(word);
    out.add(word);
    if (out.length >= limit) break;
  }
  return out;
}

String? formatCorpusTeachPack(Map<String, dynamic> pack) {
  if (pack['matched'] != true) return null;
  final Map<String, dynamic> anchor = pack['anchor'] is Map<String, dynamic>
      ? pack['anchor'] as Map<String, dynamic>
      : const <String, dynamic>{};
  final String object = '${anchor['object'] ?? ''}'.trim();

  final List<dynamic> sentences = _asList(pack['sentences']);
  final List<dynamic> verbs = _asList(pack['verbs']);
  final List<dynamic> templates = _asList(pack['glue_templates']);
  final List<dynamic> synonyms = _asList(pack['synonyms']);
  final List<dynamic> phrases = _asList(pack['phrases']);
  final List<dynamic> grammar = _asList(pack['grammar_points']);
  final List<dynamic> transforms = _asList(pack['transforms']);
  final List<dynamic> videoExamples = _asList(pack['video_examples']);
  final List<dynamic> videoRelated = _asList(pack['video_related']);
  final List<dynamic> scripts = _asList(pack['companion_scripts']);
  final Map<String, dynamic> wordMeta = pack['word_meta'] is Map<String, dynamic>
      ? pack['word_meta'] as Map<String, dynamic>
      : const <String, dynamic>{};

  if (sentences.isEmpty &&
      verbs.isEmpty &&
      templates.isEmpty &&
      videoExamples.isEmpty &&
      scripts.isEmpty) {
    return null;
  }

  final StringBuffer buf = StringBuffer();
  buf.writeln('语料库例句 · 未调用讲解模型');
  final List<String> metaParts = <String>[];
  if (object.isNotEmpty) metaParts.add(object);
  final String pos = '${wordMeta['pos'] ?? ''}'.trim();
  final String cefr = '${wordMeta['cefr'] ?? ''}'.trim();
  if (pos.isNotEmpty) metaParts.add(pos);
  if (cefr.isNotEmpty) metaParts.add(cefr);
  if (metaParts.isNotEmpty) buf.writeln('锚点：${metaParts.join(' · ')}');
  buf.writeln();

  int shown = 0;
  for (final dynamic row in sentences) {
    if (shown >= 3) break;
    if (row is! Map) continue;
    final String en = '${row['sentence_en'] ?? ''}'.trim();
    if (en.isEmpty) continue;
    final String cn = '${row['sentence_cn'] ?? ''}'.trim();
    final String cnPart = cn.isEmpty ? '' : '（$cn）';
    buf.writeln('· $en$cnPart');
    shown++;
  }

  if (verbs.isNotEmpty) {
    final List<String> verbWords = <String>[];
    for (final dynamic v in verbs) {
      final String text = '$v'.trim();
      if (text.isNotEmpty) verbWords.add(text);
      if (verbWords.length >= 3) break;
    }
    final String joined = verbWords.join(' / ');
    if (joined.isNotEmpty) buf.writeln('搭配动词：$joined');
  }

  if (phrases.isNotEmpty) {
    final List<String> phraseParts = <String>[];
    for (final dynamic row in phrases) {
      if (row is! Map) continue;
      final String phrase = '${row['phrase'] ?? ''}'.trim();
      if (phrase.isEmpty) continue;
      final String cn = '${row['cn'] ?? ''}'.trim();
      phraseParts.add(cn.isEmpty ? phrase : '$phrase（$cn）');
      if (phraseParts.length >= 3) break;
    }
    if (phraseParts.isNotEmpty) buf.writeln('语块：${phraseParts.join(' / ')}');
  }

  for (final dynamic row in templates.take(2)) {
    if (row is! Map) continue;
    final String filled =
        '${row['filled'] ?? row['template_text'] ?? ''}'.trim();
    if (filled.isNotEmpty) buf.writeln('句式：$filled');
  }

  for (final dynamic row in transforms.take(2)) {
    if (row is! Map) continue;
    final String advanced = '${row['advanced_pattern'] ?? ''}'.trim();
    if (advanced.isEmpty) continue;
    final String explain = '${row['explain'] ?? ''}'.trim();
    buf.writeln(
      '升级：$advanced${explain.isEmpty ? '' : '（$explain）'}',
    );
  }

  for (final dynamic row in grammar.take(2)) {
    if (row is! Map) continue;
    final String name = '${row['name'] ?? ''}'.trim();
    if (name.isEmpty) continue;
    final String cefr = '${row['cefr'] ?? ''}'.trim();
    final String description = '${row['description'] ?? ''}'.trim();
    final String note = '${row['note'] ?? ''}'.trim();
    final String tail = description.isNotEmpty
        ? description
        : note;
    buf.writeln(
      '语法：$name${cefr.isEmpty ? '' : '（$cefr）'}${tail.isEmpty ? '' : ' · $tail'}',
    );
  }

  if (synonyms.isNotEmpty) {
    final List<String> synWords = <String>[];
    for (final dynamic s in synonyms) {
      final dynamic word =
          s is Map ? (s['advanced_word'] ?? s['word']) : s;
      final String text = '$word'.trim();
      if (text.isNotEmpty) synWords.add(text);
      if (synWords.length >= 4) break;
    }
    final String joined = synWords.join(' / ');
    if (joined.isNotEmpty) buf.writeln('近义：$joined');
  }

  for (final dynamic row in videoExamples.take(2)) {
    if (row is! Map) continue;
    final String en = '${row['en'] ?? ''}'.trim();
    if (en.isEmpty) continue;
    final String zh = '${row['zh'] ?? ''}'.trim();
    final String media = '${row['media'] ?? ''}'.trim();
    final String zhPart = zh.isEmpty ? '' : '（$zh）';
    final String mediaPart = media.isEmpty ? '' : ' · 原剧：$media';
    buf.writeln('原剧：$en$zhPart$mediaPart');
  }

  final String? script = formatCompanionScripts(pack['companion_scripts']);
  if (script != null) {
    buf.writeln();
    buf.writeln(script);
  }

  if (videoRelated.isNotEmpty) {
    final List<String> relatedWords = <String>[];
    for (final dynamic row in videoRelated) {
      final String word = row is Map
          ? '${row['item_tag'] ?? ''}'.trim()
          : '$row'.trim();
      if (word.isNotEmpty) relatedWords.add(word);
      if (relatedWords.length >= 3) break;
    }
    if (relatedWords.isNotEmpty) {
      buf.writeln('同场景：${relatedWords.join(' / ')}');
    }
  }

  return buf.toString().trim();
}

List<dynamic> _asList(Object? value) =>
    value is List<dynamic> ? value : const <dynamic>[];

/// 语料库预置稿：讲解句加一轮挖空提问。没有英文题干则不显示。
String? formatCompanionScripts(Object? raw) {
  final List<dynamic> rows = _asList(raw);
  if (rows.isEmpty) return null;
  final StringBuffer buf = StringBuffer()..writeln('预置伴读稿 · 未调用讲解模型');
  var wrote = false;
  for (final dynamic row in rows.take(3)) {
    if (row is! Map) continue;
    final String lemma = '${row['lemma'] ?? ''}'.trim();
    final String gloss = '${row['gloss'] ?? ''}'.trim();
    final String example = '${row['example'] ?? ''}'.trim();
    final String why = '${row['why'] ?? ''}'.trim();
    if (example.isEmpty && gloss.isEmpty) continue;
    wrote = true;
    if (lemma.isNotEmpty) buf.writeln('【$lemma】');
    if (gloss.isNotEmpty) buf.writeln('释义：$gloss');
    if (why.isNotEmpty) buf.writeln('句型：$why');
    if (example.isNotEmpty) buf.writeln('跟读：$example');
    final List<dynamic> questions = _asList(row['questions']);
    for (final dynamic question in questions.take(3)) {
      if (question is! Map) continue;
      final String en = '${question['en'] ?? ''}'.trim();
      if (en.isEmpty) continue;
      final String step = '${question['step'] ?? ''}'.trim();
      final String label = switch (step) {
        'start' => '先问',
        'stuck' => '答不上',
        'ok' => '下一问',
        _ => '提问',
      };
      buf.writeln('$label：$en');
    }
  }
  if (!wrote) return null;
  return buf.toString().trim();
}

/// 绘本 / 小说的预置精讲包：读完后的讨论题，不现场生成。
///
/// 每题需要 `en`。`tier` 为 fact / opinion / transfer，`zh` 是一行中文提示。
String? formatDiscussionTeachPack(List<Map<String, String>> questions) {
  final List<Map<String, String>> ready = questions
      .where((Map<String, String> row) => (row['en'] ?? '').trim().isNotEmpty)
      .toList(growable: false);
  if (ready.isEmpty) return null;
  const Map<String, String> labels = <String, String>{
    'fact': '事实',
    'opinion': '观点',
    'transfer': '迁移',
  };
  final StringBuffer buf = StringBuffer()..writeln('读后讨论 · 未调用讲解模型');
  for (final Map<String, String> row in ready.take(3)) {
    final String tier = labels[row['tier'] ?? ''] ?? '讨论';
    final String zh = (row['zh'] ?? '').trim();
    final String zhPart = zh.isEmpty ? '' : '（$zh）';
    buf.writeln('$tier：${row['en']!.trim()}$zhPart');
  }
  return buf.toString().trim();
}
