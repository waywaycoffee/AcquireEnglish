import 'dart:convert';

import 'package:crypto/crypto.dart';

String companionKey(List<String> parts) =>
    sha256.convert(utf8.encode(jsonEncode(parts))).toString();

List<String> companionWords(String text) {
  final words = <String, String>{};
  for (final match in RegExp(
    r"[A-Za-z]+(?:['’\-][A-Za-z]+)*",
  ).allMatches(text)) {
    final word = match.group(0)!;
    words.putIfAbsent(word.toLowerCase().replaceAll('’', "'"), () => word);
  }
  return words.values.toList();
}

String? companionCorrection(Map<String, dynamic> result) {
  if (result['ok'] != true ||
      !const {
        'model_readback',
        'hint_retry',
        'praise',
      }.contains(result['outcome']))
    return null;
  return switch (result['meaning_status']) {
    'wrong' => '理解有误',
    'partial' => '要点不全',
    'correct'
        when const {
          'minor_error',
          'heavy_error',
        }.contains(result['form_status']) =>
      '表达待改进',
    _ => null,
  };
}
