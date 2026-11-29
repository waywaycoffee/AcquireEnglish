/// Curriculum knowledge nodes (structure only — no copyrighted prose).
class GrammarKnowledgeCatalog {
  const GrammarKnowledgeCatalog({
    required this.version,
    required this.items,
  });

  final String version;
  final List<GrammarKnowledgeItem> items;

  factory GrammarKnowledgeCatalog.fromJson(Map<String, dynamic> json) {
    final Object? meta = json['meta'];
    final String version = meta is Map
        ? (meta['version']?.toString() ?? '1.0.0')
        : '1.0.0';
    final Object? raw = json['grammar_list'];
    final List<GrammarKnowledgeItem> items = <GrammarKnowledgeItem>[];
    if (raw is List) {
      for (final Object? row in raw) {
        if (row is Map) {
          items.add(
            GrammarKnowledgeItem.fromJson(Map<String, dynamic>.from(row)),
          );
        }
      }
    }
    return GrammarKnowledgeCatalog(version: version, items: items);
  }

  GrammarKnowledgeItem? byId(String id) {
    for (final GrammarKnowledgeItem item in items) {
      if (item.id == id) return item;
    }
    return null;
  }

  GrammarKnowledgeItem? byChapter(int chapter) {
    for (final GrammarKnowledgeItem item in items) {
      if (item.chapterNumber == chapter) return item;
    }
    return null;
  }
}

class GrammarKnowledgeItem {
  const GrammarKnowledgeItem({
    required this.id,
    required this.name,
    required this.level,
    required this.parentId,
    required this.dependsOn,
    required this.tags,
    required this.brief,
    required this.sourceRef,
    required this.isExamKey,
  });

  final String id;
  final String name;
  final String level; // junior | senior
  final String? parentId;
  final List<String> dependsOn;
  final List<String> tags;
  final String brief;
  final String sourceRef; // chapter-01
  final bool isExamKey;

  int get chapterNumber {
    final RegExpMatch? m = RegExp(r'chapter-(\d{2})').firstMatch(sourceRef);
    if (m == null) return 0;
    return int.tryParse(m.group(1)!) ?? 0;
  }

  String get clubChapterId {
    final int n = chapterNumber;
    if (n < 1) return '';
    return 'club.ch${n.toString().padLeft(2, '0')}';
  }

  bool get isJunior => level == 'junior';
  bool get isSenior => level == 'senior';

  String get levelLabel => isJunior ? '初中' : '高中';

  factory GrammarKnowledgeItem.fromJson(Map<String, dynamic> json) {
    return GrammarKnowledgeItem(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      level: json['level']?.toString() ?? 'junior',
      parentId: json['parent_id']?.toString(),
      dependsOn: <String>[
        for (final Object? d in (json['depends_on'] as List? ?? const <Object>[]))
          if (d != null) d.toString(),
      ],
      tags: <String>[
        for (final Object? t in (json['tags'] as List? ?? const <Object>[]))
          if (t != null) t.toString(),
      ],
      brief: json['brief']?.toString() ?? '',
      sourceRef: json['source_ref']?.toString() ?? '',
      isExamKey: json['is_exam_key'] == true,
    );
  }
}
