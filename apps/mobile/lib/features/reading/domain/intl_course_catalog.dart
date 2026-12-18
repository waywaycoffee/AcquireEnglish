/// Cambridge course series shown under 出国留学 · 国际教材.
///
/// Level names and CEFR bands follow the publisher's public syllabus.
/// Lesson text is not bundled; word lists attach when the vault has them.

class IntlCourseLevel {
  const IntlCourseLevel({
    required this.code,
    required this.cefr,
    required this.detail,
  });

  final String code;
  final String cefr;
  final String detail;
}

class IntlCourseSeries {
  const IntlCourseSeries({
    required this.id,
    required this.title,
    required this.blurb,
    required this.levels,
  });

  final String id;
  final String title;
  final String blurb;
  final List<IntlCourseLevel> levels;
}

const List<IntlCourseSeries> kIntlCourseSeries = <IntlCourseSeries>[
  IntlCourseSeries(
    id: 'power-up',
    title: 'Power Up',
    blurb: '剑桥小学原版，6 个级别，从学前英语走到 A2。',
    levels: <IntlCourseLevel>[
      IntlCourseLevel(
        code: 'Level 1',
        cefr: 'Pre-A1',
        detail: '入学第一年，课堂用语和身边的词。',
      ),
      IntlCourseLevel(
        code: 'Level 2',
        cefr: 'A1',
        detail: '能用短句说自己和家庭。',
      ),
      IntlCourseLevel(
        code: 'Level 3',
        cefr: 'A1',
        detail: '故事和校园话题变长一点。',
      ),
      IntlCourseLevel(
        code: 'Level 4',
        cefr: 'A2',
        detail: '开始读短文、写几句完整的话。',
      ),
      IntlCourseLevel(
        code: 'Level 5',
        cefr: 'A2',
        detail: '话题扩到兴趣、计划和经历。',
      ),
      IntlCourseLevel(
        code: 'Level 6',
        cefr: 'A2',
        detail: '小学高段，接到 KET 之前的表达。',
      ),
    ],
  ),
  IntlCourseSeries(
    id: 'think',
    title: 'Think',
    blurb: '剑桥中学原版，Starter 到 Level 5，从 A1 走到 C1。',
    levels: <IntlCourseLevel>[
      IntlCourseLevel(
        code: 'Starter',
        cefr: 'A1',
        detail: '中学入门，先把日常对话说顺。',
      ),
      IntlCourseLevel(
        code: 'Level 1',
        cefr: 'A2',
        detail: '对应 KET 一带的阅读和写作。',
      ),
      IntlCourseLevel(
        code: 'Level 2',
        cefr: 'B1',
        detail: '对应 PET 一带，能讨论熟悉的话题。',
      ),
      IntlCourseLevel(
        code: 'Level 3',
        cefr: 'B1+',
        detail: '文章更长，观点要讲清楚。',
      ),
      IntlCourseLevel(
        code: 'Level 4',
        cefr: 'B2',
        detail: '对应 FCE 一带的读写。',
      ),
      IntlCourseLevel(
        code: 'Level 5',
        cefr: 'C1',
        detail: '高中高段，能处理抽象话题。',
      ),
    ],
  ),
];

IntlCourseSeries? intlCourseById(String? raw) {
  final String key = (raw ?? '').trim().toLowerCase();
  for (final IntlCourseSeries series in kIntlCourseSeries) {
    if (series.id == key) return series;
  }
  return null;
}

String intlCourseRoute(String id) => '/learn/intl/$id';
