import 'dart:convert';
import 'dart:io';

import 'package:common_learn_english/features/grammar/domain/grammar_knowledge.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('parses grammar_knowledge curriculum nodes', () {
    final File file = File(
      '${Directory.current.path}/../../docs/grammar_knowledge.json',
    );
    expect(file.existsSync(), isTrue);
    final Map<String, dynamic> json =
        jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    final GrammarKnowledgeCatalog catalog =
        GrammarKnowledgeCatalog.fromJson(json);
    expect(catalog.items.length, 22);
    expect(catalog.items.first.id, 'grammar-basic-sentence-complement');
    expect(catalog.items.first.chapterNumber, 1);
    expect(catalog.items.first.clubChapterId, 'club.ch01');
    final GrammarKnowledgeItem tense = catalog.byId('grammar-tense')!;
    expect(tense.isJunior, isTrue);
    expect(tense.dependsOn, contains('grammar-basic-sentence-complement'));
    expect(catalog.byChapter(14)?.name, contains('关系从句'));
  });

  test('asset grammar knowledge is loadable', () async {
    final String raw = await rootBundle.loadString(
      'assets/data/grammar/grammar_knowledge.json',
    );
    final Map<String, dynamic> json =
        jsonDecode(raw) as Map<String, dynamic>;
    final GrammarKnowledgeCatalog catalog =
        GrammarKnowledgeCatalog.fromJson(json);
    expect(catalog.items.length, 22);
  });
}
