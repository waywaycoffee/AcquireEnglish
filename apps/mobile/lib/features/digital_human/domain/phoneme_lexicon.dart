import 'dart:convert';

import 'package:flutter/services.dart';

/// 单词音素表（由 CMUdict 离线生成，见 tools/gen_word_phonemes.py）。
///
/// 表内是"该词最值得示范的 1~2 个音"，与 [phonemesForWord] 的规则兜底二选一：
/// 表里有就走表，表里没有才按拼写规则猜。
class PhonemeLexicon {
  PhonemeLexicon._();

  static final PhonemeLexicon instance = PhonemeLexicon._();

  static const String assetPath = 'assets/data/phoneme/word_phonemes.json';

  Map<String, List<String>>? _table;

  /// 是否已加载（未加载时 [lookup] 一律返回 null，调用方回落到规则）。
  bool get isLoaded => _table != null;

  int get size => _table?.length ?? 0;

  Future<void> load({AssetBundle? bundle}) async {
    if (_table != null) {
      return;
    }
    try {
      final String raw = await (bundle ?? rootBundle).loadString(assetPath);
      final Map<String, dynamic> decoded =
          json.decode(raw) as Map<String, dynamic>;
      _table = <String, List<String>>{
        for (final MapEntry<String, dynamic> e in decoded.entries)
          e.key.toLowerCase(): (e.value as List<dynamic>).cast<String>(),
      };
    } catch (_) {
      // 资源缺失或格式损坏时静默降级到规则，不影响主流程。
      _table = const <String, List<String>>{};
    }
  }

  /// 测试与调试注入用。
  void seed(Map<String, List<String>> table) => _table = table;

  void reset() => _table = null;

  List<String>? lookup(String word) => _table?[word];

  /// 记住服务端返回的结果（含空结果），下次打开不再重复请求。
  void remember(String word, List<String> hints) {
    final Map<String, List<String>> table = _table ?? <String, List<String>>{};
    table[word.toLowerCase()] = List<String>.unmodifiable(hints);
    _table = table;
  }
}
