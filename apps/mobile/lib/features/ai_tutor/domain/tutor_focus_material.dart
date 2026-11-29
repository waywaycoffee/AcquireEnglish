/// Shared focus material for 精讲跟读 + 文字答疑 (same anchor).
class TutorFocusMaterial {
  const TutorFocusMaterial({
    required this.materialType,
    required this.materialId,
    required this.label,
    this.subtitle = '',
  });

  final String materialType;
  final String materialId;
  final String label;
  final String subtitle;

  String get typeLabel => switch (materialType) {
        'chunk' || 'phrase' => '语块',
        'word' => '单词',
        'reading' => '阅读',
        _ => materialType.isEmpty ? '素材' : materialType,
      };

  String get focusLine => '$typeLabel · $materialId';

  static const TutorFocusMaterial defaultFocus = TutorFocusMaterial(
    materialType: 'chunk',
    materialId: 'it_turns_out',
    label: '语块 · it turns out',
    subtitle: '原来 / 结果是…',
  );

  static const List<TutorFocusMaterial> catalog = <TutorFocusMaterial>[
    TutorFocusMaterial(
      materialType: 'chunk',
      materialId: 'it_turns_out',
      label: '语块 · it turns out',
      subtitle: '原来 / 结果是…',
    ),
    TutorFocusMaterial(
      materialType: 'chunk',
      materialId: 'as_a_result',
      label: '语块 · as a result',
      subtitle: '因此 / 结果…',
    ),
    TutorFocusMaterial(
      materialType: 'word',
      materialId: 'library',
      label: '单词 · library',
      subtitle: '图书馆 · 词根讲解可用',
    ),
    TutorFocusMaterial(
      materialType: 'reading',
      materialId: 'generic',
      label: '阅读泛讲 · generic',
      subtitle: '通用阅读精讲脚本',
    ),
  ];

  static TutorFocusMaterial resolve({
    required String materialId,
    required String materialType,
    String? label,
  }) {
    final String mid = materialId.trim();
    final String mtype = materialType.trim();
    if (mid.isEmpty) return defaultFocus;
    for (final TutorFocusMaterial item in catalog) {
      if (item.materialId == mid &&
          (mtype.isEmpty || item.materialType == mtype)) {
        return item;
      }
    }
    final String type = mtype.isEmpty ? 'chunk' : mtype;
    return TutorFocusMaterial(
      materialType: type,
      materialId: mid,
      label: (label ?? '').trim().isEmpty
          ? '$type · $mid'
          : label!.trim(),
    );
  }
}

/// Friendly Chinese display for common personas (Pencil「小爱」).
String tutorPersonaDisplayName(String id, String fallback) {
  return switch (id) {
    'mia' => '小爱',
    'leo' => '小李',
    'emma' => 'Emma',
    'luna' => 'Luna',
    _ => fallback,
  };
}
