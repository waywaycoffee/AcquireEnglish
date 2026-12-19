import 'cambridge_catalog.dart';
import 'reading_content.dart';
import 'reading_store.dart';

enum Mark { correct, retry, review }

typedef Verdict = ({Mark mark, String reason});

String normalizeGap(String raw) => raw
    .trim()
    .toLowerCase()
    .replaceAll('’', "'")
    .replaceAll(RegExp(r'[.!?]+$'), '')
    .replaceAll(RegExp(r'\s+'), ' ');

class Transformation {
  const Transformation(
    this.original,
    this.keyword,
    this.target,
    this.accept,
    this.why,
  );
  final String original;
  final String keyword;
  final String target;
  final String why;
  final List<String> accept;
  Verdict check(String raw) {
    final String text = normalizeGap(raw);
    final List<String> words = text.split(' ');
    if (words.length < 2 ||
        words.length > 5 ||
        !RegExp(
          r"^[a-z]+(?:'[a-z]+)?(?: [a-z]+(?:'[a-z]+)?)*$",
        ).hasMatch(text)) {
      return (mark: Mark.retry, reason: '只填写横线部分的 2–5 个英语单词，不含题目已有的词。');
    }
    if (!words.contains(keyword.toLowerCase())) {
      return (mark: Mark.retry, reason: '保留完整关键词 $keyword，不要替换或改变词形。');
    }
    // Contracted auxiliaries count as two words. Never infer meaning from
    // keyword presence, or silently accept an unreviewed paraphrase.
    final int count =
        words.length + words.where((String w) => w.contains("'")).length;
    if (count > 5) return (mark: Mark.retry, reason: '缩写拆开计数后超过五词。');
    if (accept.contains(text)) return (mark: Mark.correct, reason: why);
    return (mark: Mark.review, reason: '形式合格，语义未确认。已存入本机待复核清单，请与老师核对，暂不计对错。');
  }
}

const List<Transformation> transformations = <Transformation>[
  Transformation(
    'I last travelled by train two years ago.',
    'FOR',
    'I have ___ two years.',
    <String>['not travelled by train for', 'not traveled by train for'],
    'for 后接时间跨度，否定的现在完成时表示这两年一直没有乘火车。',
  ),
  Transformation(
    'Cycling is cheaper than taking a taxi.',
    'AS',
    'Cycling is ___ taking a taxi.',
    <String>[
      'not as expensive as',
      'not so expensive as',
      'not as costly as',
      'not so costly as',
    ],
    '用 not as … as 或 not so … as 保留比较方向。',
  ),
  Transformation(
    'I last played chess three months ago.',
    'FOR',
    'I have ___ three months.',
    <String>['not played chess for'],
    '时间跨度前用 for，保留否定和过去分词。',
  ),
  Transformation(
    'The new laptop costs more than my old one.',
    'AS',
    'My old laptop was ___ the new one.',
    <String>[
      'not as expensive as',
      'not so expensive as',
      'not as costly as',
      'not so costly as',
    ],
    '比较方向改变后，用 not as expensive as 保留原意。',
  ),
];

const List<String> topicTitles = <String>['周末俱乐部', '为朋友推荐活动', '城市出行'];
const List<String> topicHints = <String>[
  '读通知 · 听改期 · 写确认',
  '比较推荐 · 口头解释 · 回复邮件',
  '观点与搭配 · 关键词改写 · 看图表达',
];
const String ketNotice =
    'Weekend cycling club\nOnly members aged twelve or over may ride. Book before Friday. Bring a helmet every week except on the indoor training day.';
const String petProfile =
    'Nora wants to make a present for her sister. She has £12, is free after lunch on Saturday and has never worked with clay.';
const String petAdvice =
    'Alex recommends Clay Corner. Its Saturday class starts at two. The £12 fee includes tools and clay, and the tutor guides complete beginners. You can take a bowl home.\n\nSam prefers Open Studio. For £8 you get a workbench all afternoon on Saturday, but there is no teacher and experienced potters must bring their own clay.';
const String fceViews =
    'Ada • My bike gets me from door to door. I can avoid the rush hour, but the lack of secure parking occasionally puts me off.\n\nRavi • The railway is by no means cheap. Even so, I can get through a surprising amount of work on the train, provided I get a seat.';
const List<List<ReadItem>> topicItems = <List<ReadItem>>[
  <ReadItem>[
    ReadItem(
      0,
      ketNotice,
      'Who can ride this weekend?',
      <String>['A member aged 12', 'A visitor aged 14', 'A member aged 10'],
      0,
      'only 同时限制会员身份和年龄。before Friday 表示周五以前。except 只让室内训练日免带头盔。',
    ),
    ReadItem(
      1,
      'Climbing centre · Visitors aged fourteen or over can book online. Younger visitors must come with an adult. The desk closes at noon.',
      'Who must bring an adult?',
      <String>['A 16-year-old', 'A 13-year-old', 'A 14-year-old'],
      1,
      '先找限制对象。younger 指不到 14 岁的人，不是所有人。',
    ),
    ReadItem(
      0,
      'Blue school bus · Only pupils with a pass can travel. Be at the east gate before 8:15. The bus leaves at 8:20.',
      'Which pupil follows the notice?',
      <String>[
        'A visitor at 8:10',
        'A pupil with a pass at 8:18',
        'A pupil with a pass at 8:10',
      ],
      2,
      '先核对乘车证，再看要求的到达时间，不要用发车时间替代。',
    ),
    ReadItem(
      0,
      'Skating rink · Wear gloves at all sessions except the beginners’ lesson. Book before Wednesday.',
      'Who may skate without gloves?',
      <String>[
        'People in the beginners’ lesson',
        'Anyone booking on Tuesday',
        'All visitors on Wednesday',
      ],
      0,
      'except 只修饰初学者课，预订日期不影响规则。',
    ),
  ],
  <ReadItem>[
    ReadItem(
      0,
      '$petProfile\n\n$petAdvice',
      'Which recommendation meets all her needs?',
      <String>[
        'Open Studio because it costs less',
        'Clay Corner because it offers teaching and materials',
        'Neither because both are in the morning',
      ],
      1,
      'Nora 是初学者，预算含材料共 £12。Clay Corner 有指导并包材料，便宜的工作台没有老师。',
    ),
    ReadItem(
      1,
      'Imran wants to build a kite with his little brother. They need help, have £15 between them and are free on Sunday morning.',
      'Choose the best session.',
      <String>[
        'Wind Lab · Sunday 10, £14 per pair, guided',
        'Craft Shed · Sunday 9, £6 each, work alone',
        'Fly High · Saturday 11, £12 per pair, tutor',
      ],
      0,
      'Wind Lab 同时满足时间、两人总价和指导三项要求。',
    ),
    ReadItem(
      0,
      'Rosa wants to learn to cook a meat-free dish after school on Tuesday. She can spend £9 including ingredients.',
      'What should she choose?',
      <String>[
        'Pasta · Tuesday 5, £8 plus £3 for vegetables',
        'Soup · Tuesday noon, £7 with ingredients',
        'Curry · Tuesday 5, vegetarian, £9 all in',
      ],
      2,
      'after school 排除午间课，all in 表示材料已包括。',
    ),
    ReadItem(
      0,
      'Leo needs a quiet indoor place to practise a speech with one friend on Friday evening. They need to record themselves.',
      'Which venue suits them?',
      <String>[
        'Library · quiet area, no talking',
        'Media room · soundproof space for two, microphones, open until 9 on Fridays',
        'Outdoor theatre · free, recording allowed',
      ],
      1,
      '室内、两人练习、录音和时间都要满足。',
    ),
  ],
  <ReadItem>[
    ReadItem(
      0,
      fceViews,
      'Which statement captures both qualifications?',
      <String>[
        'Both object mainly to ticket prices.',
        'Neither sees a disadvantage.',
        'Ada worries about storage, while Ravi needs a seat to work.',
      ],
      2,
      'puts me off 引出骑车的顾虑，provided 引出高效工作的前提。',
    ),
    ReadItem(
      1,
      'The city hopes to ease congestion by improving local rail links.',
      'Which expression also means making traffic less severe?',
      <String>['reduce congestion', 'raise congestion', 'set congestion'],
      0,
      'ease / reduce congestion 都表示缓解拥堵。',
    ),
  ],
];

class WritingPrompt {
  const WritingPrompt(this.brief, this.points, this.example);
  final String brief;
  final String example;
  final List<String> points;
  List<String> missing(String draft, List<int> checked) => <String>[
    for (final (int i, String point) in points.indexed)
      if (!checked.contains(i) || draft.trim().isEmpty) point,
  ];
  bool get email => points.length == 4;
  bool reasonPresent(String text) => RegExp(
    r'\b(because|since|as|so|therefore|which means|that way|reason|otherwise)\b',
    caseSensitive: false,
  ).hasMatch(text);
}

const WritingPrompt clubMessage = WritingPrompt(
  'Write to Ben. Confirm the new time and meeting place, and remind him what to bring.',
  <String>['新时间', '集合地点', '需要携带的物品'],
  'Hi Ben, we are meeting at eleven this Saturday by the main gate. Please bring your helmet. See you there!',
);
const WritingPrompt activityMail = WritingPrompt(
  'From Nora\nWhich class should I try? Why would it suit me? When should we meet? What should I bring?\n\nReply to Nora in about 100 words.',
  <String>['明确推荐哪一节课', '解释为什么适合 Nora', '提出见面时间', '回答需要携带什么'],
  'Hi Nora,\nI would choose Clay Corner because you want to make a present and you have never used clay before. The teacher will show you how to make a bowl for your sister. The whole class costs twelve pounds, so it fits your budget. Open Studio is cheaper, but there is no one to help you there. Shall we meet outside the shop at half past one on Saturday? The lesson starts at two. You only need your money and an old shirt because tools and clay are included.\nSee you soon,\nAlex',
);

class SkillProgress {
  SkillProgress(this.store);
  final ReadingStore store;
  CambridgeLevelId get level => store.level;
  String get title => topicTitles[level.index];
  String get key => 'skill.v1.${level.name}';
  String value(String name) => store.note('$key.$name');
  Future<void> save(String name, String text) =>
      store.saveNote('$key.$name', text);
  int get stage => int.tryParse(value('stage')) ?? 0;
  int get today => store.today;
  // Consecutive reviews must use new material on distinct calendar days.
  int? get due {
    final int? end = int.tryParse(value('finished'));
    if (end == null || value('week').isNotEmpty) return null;
    final int? next = int.tryParse(value('next'));
    if (next == null) return end + 1;
    return next + 1 > end + 7 ? next + 1 : end + 7;
  }

  bool get dueNow => due != null && due! <= today;
  bool get weekly => value('next').isNotEmpty;
  bool get finished => value('finished').isNotEmpty;
  Future<void> advance(int from) async {
    if (stage == from) await save('stage', '${from + 1}');
  }

  Future<void> finish() async {
    if (!finished) await save('finished', '$today');
  }

  Future<void> review() async {
    if (dueNow) await save(weekly ? 'week' : 'next', '$today');
  }

  List<ReadItem> get items => topicItems[level.index];
  List<int> get pending => <int>[
    for (int i = 0; i < transformations.length; i++)
      if (value('accepted$i').isNotEmpty &&
          transformations[i].check(value('accepted$i')).mark == Mark.review &&
          value('teacher$i').isEmpty)
        i,
  ];
  Future<void> recordGap(int i, String input) async {
    if (value('first$i').isEmpty) await save('first$i', input.trim());
  }
}
