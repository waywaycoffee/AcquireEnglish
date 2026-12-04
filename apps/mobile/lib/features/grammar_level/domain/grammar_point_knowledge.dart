/// The old chapter catalog is reference material inside the learning path.
/// Tense chapters serve eight points; reduction chapters combine where needed.
List<String> knowledgeIdsForGrammarPoint(String pointId) {
  if (const <String>{
    'G-PRES-SIMPLE',
    'G-PRES-PROGRESSIVE',
    'G-PAST-SIMPLE',
    'G-FUTURE-SIMPLE',
    'G-PAST-PROGRESSIVE',
    'G-PRES-PERFECT',
    'G-PAST-PERFECT',
    'G-PERF-PROGRESSIVE',
  }.contains(pointId)) {
    return const <String>['grammar-tense'];
  }
  return switch (pointId) {
    'G-ADVERBIAL-CLAUSE-REDUCTION' => const <String>[
      'grammar-adverbial-clause-reduction-1',
      'grammar-adverbial-clause-reduction-2',
    ],
    'G-CLAUSE-REDUCTION-GENERAL' => const <String>[
      'grammar-clause-reduction-general',
      'grammar-clause-reduction-practice',
    ],
    _ => <String>[
      pointId.replaceFirst(RegExp('^G-'), 'grammar-').toLowerCase(),
    ],
  };
}
