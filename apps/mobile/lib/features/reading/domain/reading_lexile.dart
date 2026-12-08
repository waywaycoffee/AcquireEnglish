/// 蓝思（Lexile）换算：把书目自带的 CEFR 等级映射到业界常用的
/// CEFR ↔ Lexile 对照区间，供书卡直接展示。
///
/// 说明：蓝思官方指数需要 MetaMetrics 专有公式与词频库，App 内不做仿造；
/// 这里给的是「等级区间」，文案统一写「蓝思约 …L」，避免被当成官方测评值。
String readingLexileFromLevel(String level) {
  switch (level.trim().toUpperCase()) {
    case 'A0':
    case 'PRE-A1':
      return '蓝思约 BR-200L';
    case 'A1':
      return '蓝思约 200L-400L';
    case 'A2':
      return '蓝思约 400L-600L';
    case 'B1':
      return '蓝思约 600L-800L';
    case 'B2':
      return '蓝思约 800L-1000L';
    case 'C1':
      return '蓝思约 1000L-1200L';
    case 'C2':
      return '蓝思约 1200L-1400L';
    default:
      return '';
  }
}

/// 无等级的文本用轻量文本指标粗估，只用于给用户一个量级参考。
String readingLexileEstimateForText(String text) {
  final String sample = text.length > 4000 ? text.substring(0, 4000) : text;
  final List<String> words = RegExp(r"[A-Za-z']+").allMatches(sample)
      .map((RegExpMatch m) => m.group(0)!.toLowerCase())
      .toList(growable: false);
  if (words.length < 40) return '';
  final double avgWordLen =
      words.fold<int>(0, (int a, String w) => a + w.length) / words.length;
  final List<String> sentences = sample
      .split(RegExp(r'[.!?]+'))
      .where((String s) => s.trim().isNotEmpty)
      .toList(growable: false);
  final double avgSentenceWords =
      sentences.isEmpty ? words.length.toDouble() : words.length / sentences.length;
  // 简化打分：句子越长、词越长，蓝思越高（仅量级参考）。
  final double score = (avgSentenceWords - 6) * 28 + (avgWordLen - 4) * 260;
  final int lexile = (100 + score).clamp(100, 1400).round();
  final int lo = (lexile - 100).clamp(0, 1300);
  final int hi = (lexile + 100).clamp(100, 1400);
  return '蓝思约 ${lo}L-${hi}L';
}
