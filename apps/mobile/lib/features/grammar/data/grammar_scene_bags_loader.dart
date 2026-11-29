import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const String kGrammarSceneBagsAsset = 'assets/data/grammar/scene_bags.json';

class GrammarSceneBag {
  const GrammarSceneBag({
    required this.id,
    required this.titleZh,
    required this.blurb,
    required this.nodeIds,
    required this.chapterHints,
  });

  final String id;
  final String titleZh;
  final String blurb;
  final List<String> nodeIds;
  final List<int> chapterHints;

  factory GrammarSceneBag.fromJson(Map<String, dynamic> json) {
    return GrammarSceneBag(
      id: json['id']?.toString() ?? '',
      titleZh: json['titleZh']?.toString() ?? '',
      blurb: json['blurb']?.toString() ?? '',
      nodeIds: <String>[
        for (final Object? x in (json['nodeIds'] as List? ?? const <Object>[]))
          if (x != null) x.toString(),
      ],
      chapterHints: <int>[
        for (final Object? x in (json['chapterHints'] as List? ?? const <Object>[]))
          if (x is num) x.toInt(),
      ],
    );
  }
}

class GrammarSceneBagCatalog {
  const GrammarSceneBagCatalog({required this.bags});

  final List<GrammarSceneBag> bags;

  factory GrammarSceneBagCatalog.fromJson(Map<String, dynamic> json) {
    final List<GrammarSceneBag> bags = <GrammarSceneBag>[];
    final Object? raw = json['bags'];
    if (raw is List) {
      for (final Object? row in raw) {
        if (row is Map) {
          bags.add(GrammarSceneBag.fromJson(Map<String, dynamic>.from(row)));
        }
      }
    }
    return GrammarSceneBagCatalog(bags: bags);
  }
}

final grammarSceneBagsProvider =
    FutureProvider<GrammarSceneBagCatalog>((Ref ref) async {
  final String raw = await rootBundle.loadString(kGrammarSceneBagsAsset);
  final Object? decoded = jsonDecode(raw);
  if (decoded is! Map) throw StateError('情景袋损坏');
  return GrammarSceneBagCatalog.fromJson(Map<String, dynamic>.from(decoded));
});
