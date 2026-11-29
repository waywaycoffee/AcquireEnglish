import 'dart:convert';

import 'package:common_learn_english/features/grammar/data/grammar_scene_bags_loader.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('scene bags asset lists preset bags with node links', () async {
    final String raw = await rootBundle.loadString(kGrammarSceneBagsAsset);
    final GrammarSceneBagCatalog catalog = GrammarSceneBagCatalog.fromJson(
      jsonDecode(raw) as Map<String, dynamic>,
    );
    expect(catalog.bags.length, greaterThanOrEqualTo(4));
    expect(catalog.bags.first.nodeIds, isNotEmpty);
  });
}
