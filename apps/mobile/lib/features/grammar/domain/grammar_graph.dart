/// Knowledge-graph models. Full content lives on ECS; App only caches outline
/// + expanded chapters in memory.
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
    this.expandable = false,
    this.childrenLoaded = false,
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
  final bool expandable;
  final bool childrenLoaded;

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
        expandable: json['expandable'] == true,
        childrenLoaded: json['childrenLoaded'] == true,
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

/// Expandable trunk tree from `/api/grammar/graph/outline`.
class GrammarTreeNode {
  const GrammarTreeNode({
    required this.id,
    required this.titleZh,
    this.kind = '',
    this.chapter,
    this.expandable = false,
    this.childrenLoaded = false,
    this.children = const <GrammarTreeNode>[],
  });

  final String id;
  final String titleZh;
  final String kind;
  final int? chapter;
  final bool expandable;
  final bool childrenLoaded;
  final List<GrammarTreeNode> children;

  factory GrammarTreeNode.fromJson(Map<String, dynamic> json) =>
      GrammarTreeNode(
        id: '${json['id'] ?? ''}'.trim(),
        titleZh: '${json['titleZh'] ?? ''}'.trim(),
        kind: '${json['kind'] ?? ''}'.trim(),
        chapter: json['chapter'] is int
            ? json['chapter'] as int
            : int.tryParse('${json['chapter'] ?? ''}'),
        expandable: json['expandable'] == true ||
            (json['children'] is List && (json['children'] as List).isNotEmpty),
        childrenLoaded: json['childrenLoaded'] == true ||
            (json['children'] is List && (json['children'] as List).isNotEmpty),
        children: (json['children'] as List<dynamic>? ?? const <dynamic>[])
            .whereType<Map>()
            .map(
              (Map e) => GrammarTreeNode.fromJson(
                Map<String, dynamic>.from(e),
              ),
            )
            .toList(),
      );
}

class GrammarClubGraph {
  const GrammarClubGraph({
    required this.nodes,
    required this.edges,
    required this.chapters,
    this.tree,
    this.sourceRepo = '',
    this.sourceBook = '',
  });

  final List<GrammarGraphNode> nodes;
  final List<GrammarGraphEdge> edges;
  final List<Map<String, dynamic>> chapters;
  final GrammarTreeNode? tree;
  final String sourceRepo;
  final String sourceBook;

  factory GrammarClubGraph.fromOutlineJson(Map<String, dynamic> json) {
    final Map<String, dynamic> source =
        (json['source'] as Map?)?.cast<String, dynamic>() ??
            const <String, dynamic>{};
    final GrammarTreeNode? tree = json['tree'] is Map
        ? GrammarTreeNode.fromJson(
            Map<String, dynamic>.from(json['tree'] as Map),
          )
        : null;
    return GrammarClubGraph(
      nodes: (json['nodes'] as List<dynamic>? ?? const <dynamic>[])
          .whereType<Map>()
          .map(
            (Map e) => GrammarGraphNode.fromJson(
              Map<String, dynamic>.from(e),
            ),
          )
          .where((GrammarGraphNode n) => n.id.isNotEmpty)
          .toList(),
      edges: (json['edges'] as List<dynamic>? ?? const <dynamic>[])
          .whereType<Map>()
          .map(
            (Map e) => GrammarGraphEdge.fromJson(
              Map<String, dynamic>.from(e),
            ),
          )
          .toList(),
      chapters: (json['chapters'] as List<dynamic>? ?? const <dynamic>[])
          .whereType<Map>()
          .map((Map e) => Map<String, dynamic>.from(e))
          .toList(),
      tree: tree,
      sourceRepo: '${source['repo'] ?? ''}',
      sourceBook: '${source['book'] ?? ''}',
    );
  }

  GrammarGraphNode? byId(String id) {
    for (final GrammarGraphNode n in nodes) {
      if (n.id == id) return n;
    }
    return null;
  }

  List<GrammarGraphNode> scaffoldLeaves() =>
      nodes.where((GrammarGraphNode n) => n.kind == 'scaffold_leaf').toList();
}

class GrammarChapterDetail {
  const GrammarChapterDetail({
    required this.chapter,
    required this.id,
    required this.titleZh,
    required this.children,
  });

  final int chapter;
  final String id;
  final String titleZh;
  final List<GrammarGraphNode> children;

  factory GrammarChapterDetail.fromJson(Map<String, dynamic> json) =>
      GrammarChapterDetail(
        chapter: json['chapter'] is int
            ? json['chapter'] as int
            : int.tryParse('${json['chapter'] ?? ''}') ?? 0,
        id: '${json['id'] ?? ''}'.trim(),
        titleZh: '${json['titleZh'] ?? ''}'.trim(),
        children: (json['children'] as List<dynamic>? ?? const <dynamic>[])
            .whereType<Map>()
            .map(
              (Map e) => GrammarGraphNode.fromJson(
                Map<String, dynamic>.from(e)..['kind'] = 'section',
              ),
            )
            .toList(),
      );
}
