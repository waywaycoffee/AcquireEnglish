/// Exam-tier vocabulary goals (syllabus cores on ECS).
enum VocabGoal {
  ket(
    id: 'ket',
    label: 'KET',
    subtitle: '剑桥入门',
    syllabusBookId: 'ket_core',
  ),
  pet(
    id: 'pet',
    label: 'PET',
    subtitle: '剑桥初级',
    syllabusBookId: 'pet_core',
  ),
  zhongkao(
    id: 'zhongkao',
    label: '中考',
    subtitle: '初中核心',
    syllabusBookId: 'junior_high_core',
  ),
  gaokao(
    id: 'gaokao',
    label: '高考',
    subtitle: '高中核心',
    syllabusBookId: 'gaokao_core',
  ),
  ielts(
    id: 'ielts',
    label: '雅思',
    subtitle: 'IELTS 核心',
    syllabusBookId: 'ielts_core',
  ),
  toefl(
    id: 'toefl',
    label: '托福',
    subtitle: 'TOEFL 核心',
    syllabusBookId: 'toefl_core',
  );

  const VocabGoal({
    required this.id,
    required this.label,
    required this.subtitle,
    required this.syllabusBookId,
  });

  final String id;
  final String label;
  final String subtitle;
  final String syllabusBookId;

  static VocabGoal fromId(String? raw) {
    final String id = (raw ?? '').trim().toLowerCase();
    for (final VocabGoal g in values) {
      if (g.id == id) return g;
    }
    return VocabGoal.gaokao;
  }
}
