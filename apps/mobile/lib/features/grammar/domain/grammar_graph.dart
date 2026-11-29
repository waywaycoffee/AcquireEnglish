/// Knowledge-graph seed from grammar-club (旋元佑《语法俱乐部》结构化抽取).
class GrammarExample {
  const GrammarExample({
    required this.sentenceEn,
    this.sentenceZh = '',
    this.sourceType = 'system_typical',
    this.sourceLabel = '',
  });

  final String sentenceEn;
  final String sentenceZh;
  final String sourceType;
  final String sourceLabel;

  factory GrammarExample.fromJson(Map<String, dynamic> json) => GrammarExample(
        sentenceEn: '${json['sentenceEn'] ?? ''}'.trim(),
        sentenceZh: '${json['sentenceZh'] ?? ''}'.trim(),
        sourceType: '${json['sourceType'] ?? 'system_typical'}'.trim(),
        sourceLabel: '${json['sourceLabel'] ?? ''}'.trim(),
      );
}

class GrammarGraphNode {
  const GrammarGraphNode({
    required this.id,
    required this.titleZh,
    required this.kind,
    this.chapter,
    this.scaffoldPath,
    this.partId,
    this.parentId,
    this.definitionZh = '',
    this.source = '',
    this.sourceUrl = '',
    this.examples = const <GrammarExample>[],
    this.masteryDefault = 0,
  });

  final String id;
  final String titleZh;
  final String kind;
  final int? chapter;
  final String? scaffoldPath;
  final String? partId;
  final String? parentId;
  final String definitionZh;
  final String source;
  final String sourceUrl;
  final List<GrammarExample> examples;
  final double masteryDefault;

  factory GrammarGraphNode.fromJson(Map<String, dynamic> json) =>
      GrammarGraphNode(
        id: '${json['id'] ?? ''}'.trim(),
        titleZh: '${json['titleZh'] ?? ''}'.trim(),
        kind: '${json['kind'] ?? ''}'.trim(),
        chapter: json['chapter'] is int
            ? json['chapter'] as int
            : int.tryParse('${json['chapter'] ?? ''}'),
        scaffoldPath: (json['scaffoldPath'] as String?)?.trim(),
        partId: (json['partId'] as String?)?.trim(),
        parentId: (json['parentId'] as String?)?.trim(),
        definitionZh: '${json['definitionZh'] ?? ''}'.trim(),
        source: '${json['source'] ?? ''}'.trim(),
        sourceUrl: '${json['sourceUrl'] ?? ''}'.trim(),
        examples: (json['examples'] as List<dynamic>? ?? const <dynamic>[])
            .whereType<Map>()
            .map(
              (Map e) => GrammarExample.fromJson(
                Map<String, dynamic>.from(e),
              ),
            )
            .toList(),
        masteryDefault: (json['masteryDefault'] as num?)?.toDouble() ?? 0,
      );
}

class GrammarGraphEdge {
  const GrammarGraphEdge({
    required this.from,
    required this.to,
    required this.relation,
  });

  final String from;
  final String to;
  final String relation;

  factory GrammarGraphEdge.fromJson(Map<String, dynamic> json) =>
      GrammarGraphEdge(
        from: '${json['from'] ?? ''}'.trim(),
        to: '${json['to'] ?? ''}'.trim(),
        relation: '${json['relation'] ?? ''}'.trim(),
      );
}

class GrammarClubGraph {
  const GrammarClubGraph({
    required this.nodes,
    required this.edges,
    required this.chapters,
    this.sourceRepo = '',
    this.sourceBook = '',
  });

  final List<GrammarGraphNode> nodes;
  final List<GrammarGraphEdge> edges;
  final List<Map<String, dynamic>> chapters;
  final String sourceRepo;
  final String sourceBook;

  GrammarGraphNode? byId(String id) {
    for (final GrammarGraphNode n in nodes) {
      if (n.id == id) return n;
    }
    return null;
  }

  List<GrammarGraphNode> sectionsOfChapter(int chapter) => nodes
      .where(
        (GrammarGraphNode n) => n.kind == 'section' && n.chapter == chapter,
      )
      .toList();

  List<GrammarGraphNode> scaffoldLeaves() =>
      nodes.where((GrammarGraphNode n) => n.kind == 'scaffold_leaf').toList();
}
