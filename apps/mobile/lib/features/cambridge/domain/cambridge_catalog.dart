/// Cambridge English study track for KET (A2 Key), PET (B1 Preliminary)
/// and FCE (B2 First).
///
/// Paper shape follows the public Cambridge exam format. Practice lines are
/// original. Local resource packs are an index of the study library: word
/// books already in the app can open; past papers and media stay out of the
/// APK until they are extracted to the server.

enum CambridgeLevelId { ket, pet, fce }

enum CambridgeSkillId {
  vocab,
  papers,
  listening,
  speaking,
  writing,
  courses,
}

enum CambridgeFocus { reading, writing, listening, speaking, grammar }

enum CambridgePackKind { vocab, paper, listening, speaking, writing, course }

class CambridgePart {
  const CambridgePart({
    required this.title,
    required this.detail,
    required this.focus,
    this.questions = 0,
  });

  final String title;
  final String detail;
  final CambridgeFocus focus;
  final int questions;
}

class CambridgePaper {
  const CambridgePaper({
    required this.title,
    required this.minutesLabel,
    required this.parts,
    this.questionCount = 0,
    this.weight = '',
  });

  final String title;
  final String minutesLabel;
  final int questionCount;
  final String weight;
  final List<CambridgePart> parts;

  int get countedQuestions => parts.fold<int>(
        0,
        (int sum, CambridgePart part) => sum + part.questions,
      );

  String get metaLabel {
    final String count = questionCount > 0 ? ' · $questionCount 题' : '';
    final String share = weight.isEmpty ? '' : ' · $weight';
    return '$minutesLabel$count$share';
  }
}

class CambridgePractice {
  const CambridgePractice({
    required this.title,
    required this.brief,
    this.editorPrompt = '',
    this.targetWords = 0,
  });

  final String title;
  final String brief;

  /// When set, the writing editor opens with this task. Empty for speaking.
  final String editorPrompt;
  final int targetWords;
}

class CambridgePack {
  const CambridgePack({
    required this.title,
    required this.detail,
    required this.kind,
    this.ready = false,
  });

  final String title;
  final String detail;
  final CambridgePackKind kind;

  /// Word books already on the syllabus shelf.
  /// Everything else is indexed only.
  final bool ready;
}

class CambridgeLevel {
  const CambridgeLevel({
    required this.id,
    required this.code,
    required this.title,
    required this.cefr,
    required this.examName,
    required this.durationLabel,
    required this.wordTargetLabel,
    required this.blurb,
    required this.papers,
    required this.packs,
    required this.writingTasks,
    required this.speakingTasks,
  });

  final CambridgeLevelId id;
  final String code;
  final String title;
  final String cefr;
  final String examName;
  final String durationLabel;
  final String wordTargetLabel;
  final String blurb;
  final List<CambridgePaper> papers;
  final List<CambridgePack> packs;
  final List<CambridgePractice> writingTasks;
  final List<CambridgePractice> speakingTasks;

  String get familyId => id.name;
}

class CambridgeSkill {
  const CambridgeSkill({
    required this.id,
    required this.title,
    required this.subtitle,
  });

  final CambridgeSkillId id;
  final String title;
  final String subtitle;
}

const List<CambridgeSkill> kCambridgeSkills = <CambridgeSkill>[
  CambridgeSkill(
    id: CambridgeSkillId.vocab,
    title: '词汇',
    subtitle: '这级词书，先背再做题',
  ),
  CambridgeSkill(
    id: CambridgeSkillId.papers,
    title: '卷面',
    subtitle: '每部分考什么、多少题',
  ),
  CambridgeSkill(
    id: CambridgeSkillId.listening,
    title: '听力',
    subtitle: '按 Part 听，录音放两遍',
  ),
  CambridgeSkill(
    id: CambridgeSkillId.speaking,
    title: '口语',
    subtitle: '两人一组，按部分开口',
  ),
  CambridgeSkill(
    id: CambridgeSkillId.writing,
    title: '写作',
    subtitle: '按字数写一封或一篇',
  ),
  CambridgeSkill(
    id: CambridgeSkillId.courses,
    title: '课程',
    subtitle: '网课和主题视频索引',
  ),
];

const List<CambridgeLevel> kCambridgeLevels = <CambridgeLevel>[
  CambridgeLevel(
    id: CambridgeLevelId.ket,
    code: 'KET',
    title: 'KET',
    cefr: 'A2',
    examName: 'A2 Key',
    durationLabel: '约 1 小时 40 分',
    wordTargetLabel: '约 1,500 词',
    blurb: '能读懂通知和短文，写简短留言，听慢速日常对话。',
    papers: <CambridgePaper>[
      CambridgePaper(
        title: '阅读与写作',
        minutesLabel: '60 分钟',
        questionCount: 32,
        weight: '50%',
        parts: <CambridgePart>[
          CambridgePart(
            title: 'Part 1 短文选择',
            detail: '读 6 则通知、留言或标识，选出每则的主要意思。',
            focus: CambridgeFocus.reading,
            questions: 6,
          ),
          CambridgePart(
            title: 'Part 2 信息匹配',
            detail: '3 篇同主题短文，把 7 个问题配到对应的一篇。',
            focus: CambridgeFocus.reading,
            questions: 7,
          ),
          CambridgePart(
            title: 'Part 3 长文选择',
            detail: '读一篇较长文章，做细节和主旨选择。',
            focus: CambridgeFocus.reading,
            questions: 5,
          ),
          CambridgePart(
            title: 'Part 4 选择填空',
            detail: '一篇说明文，每空从三个词里选一个。',
            focus: CambridgeFocus.grammar,
            questions: 6,
          ),
          CambridgePart(
            title: 'Part 5 开放填空',
            detail: '一封邮件，每空只填一个词。',
            focus: CambridgeFocus.grammar,
            questions: 6,
          ),
          CambridgePart(
            title: 'Part 6 短信或邮件',
            detail: '按提示写一封短信或邮件，至少 25 词。',
            focus: CambridgeFocus.writing,
            questions: 1,
          ),
          CambridgePart(
            title: 'Part 7 看图写故事',
            detail: '根据三幅图写一个小故事，至少 35 词。',
            focus: CambridgeFocus.writing,
            questions: 1,
          ),
        ],
      ),
      CambridgePaper(
        title: '听力',
        minutesLabel: '约 30 分钟',
        questionCount: 25,
        weight: '25%',
        parts: <CambridgePart>[
          CambridgePart(
            title: 'Part 1 听对话选图',
            detail: '5 段短对话，每段选出正确的图片。',
            focus: CambridgeFocus.listening,
            questions: 5,
          ),
          CambridgePart(
            title: 'Part 2 听独白填空',
            detail: '听一段说明，填名字、数字、日期或时间。',
            focus: CambridgeFocus.listening,
            questions: 5,
          ),
          CambridgePart(
            title: 'Part 3 长对话选择',
            detail: '听一段较长对话，抓具体信息和态度。',
            focus: CambridgeFocus.listening,
            questions: 5,
          ),
          CambridgePart(
            title: 'Part 4 短篇主旨',
            detail: '5 段短录音，选出每段的主要意思。',
            focus: CambridgeFocus.listening,
            questions: 5,
          ),
          CambridgePart(
            title: 'Part 5 信息匹配',
            detail: '听一段较长录音，把信息对到正确选项。',
            focus: CambridgeFocus.listening,
            questions: 5,
          ),
        ],
      ),
      CambridgePaper(
        title: '口语',
        minutesLabel: '8–10 分钟',
        weight: '25%',
        parts: <CambridgePart>[
          CambridgePart(
            title: 'Part 1 问答',
            detail: '考官问姓名、日常和喜好，并请你多说一句。',
            focus: CambridgeFocus.speaking,
          ),
          CambridgePart(
            title: 'Part 2 看图讨论',
            detail: '和同伴看同一组图片，比较、描述，再说自己的看法。',
            focus: CambridgeFocus.speaking,
          ),
        ],
      ),
    ],
    packs: <CambridgePack>[
      CambridgePack(
        title: 'KET 核心词巧记速练',
        detail: '词书架里可直接打开',
        kind: CambridgePackKind.vocab,
        ready: true,
      ),
      CambridgePack(
        title: '14 天攻克 KET 核心词汇',
        detail: '词书架里可直接打开',
        kind: CambridgePackKind.vocab,
        ready: true,
      ),
      CambridgePack(
        title: '官方词汇表',
        detail: '约 1,500 词，抽取后并入词书',
        kind: CambridgePackKind.vocab,
      ),
      CambridgePack(
        title: '2000 词自律循环记',
        detail: '30 天循环，含主题视频索引',
        kind: CambridgePackKind.vocab,
      ),
      CambridgePack(
        title: '真题 1–7',
        detail: '题目和听力还在抽取',
        kind: CambridgePackKind.paper,
      ),
      CambridgePack(
        title: '新东方 8 套模拟',
        detail: '题目和听力还在抽取',
        kind: CambridgePackKind.paper,
      ),
      CambridgePack(
        title: 'Exam Booster 与 Trainer',
        detail: '练习册已登记',
        kind: CambridgePackKind.paper,
      ),
      CambridgePack(
        title: '听力从突破到卓越',
        detail: 'I、II 与精听音频已登记',
        kind: CambridgePackKind.listening,
      ),
      CambridgePack(
        title: '口语模板与 14 周计划',
        detail: '话题库已登记，范文不进安装包',
        kind: CambridgePackKind.speaking,
      ),
      CambridgePack(
        title: '写作真题与高分句型',
        detail: '2023–2025 汇总已登记',
        kind: CambridgePackKind.writing,
      ),
      CambridgePack(
        title: 'Complete 综合课',
        detail: '50 节，视频走服务器',
        kind: CambridgePackKind.course,
      ),
      CambridgePack(
        title: '词汇主题视频',
        detail: '81 个主题，视频走服务器',
        kind: CambridgePackKind.course,
      ),
    ],
    writingTasks: <CambridgePractice>[
      CambridgePractice(
        title: '给朋友回一封短邮件',
        brief: '至少 25 词。说你周六能见面，提议时间，并说想做什么。',
        targetWords: 25,
        editorPrompt:
            'Your friend Sam wants to meet you this Saturday. '
            'Write an email of at least 25 words. '
            'Say you can come, suggest a time, and say what you want to do.',
      ),
      CambridgePractice(
        title: '三幅图写成小故事',
        brief: '至少 35 词。你错过公交，同学停下来帮忙，你们一起到了学校。',
        targetWords: 35,
        editorPrompt:
            'Write a story of at least 35 words. You miss the bus. '
            'A classmate stops to help. You arrive at school together.',
      ),
    ],
    speakingTasks: <CambridgePractice>[
      CambridgePractice(
        title: '介绍一个日常习惯',
        brief: '用四五句说你通常几点起床、和谁吃早饭、周末做什么。',
      ),
      CambridgePractice(
        title: '比较两种周末',
        brief: '一张是在家休息，一张是和朋友出门。说你更喜欢哪一种，为什么。',
      ),
    ],
  ),
  CambridgeLevel(
    id: CambridgeLevelId.pet,
    code: 'PET',
    title: 'PET',
    cefr: 'B1',
    examName: 'B1 Preliminary',
    durationLabel: '约 2 小时 12 分',
    wordTargetLabel: '约 3,500 词',
    blurb: '能读懂文章大意，写约 100 词的邮件和故事，跟上日常讨论。',
    papers: <CambridgePaper>[
      CambridgePaper(
        title: '阅读',
        minutesLabel: '45 分钟',
        questionCount: 32,
        weight: '25%',
        parts: <CambridgePart>[
          CambridgePart(
            title: 'Part 1 短文选择',
            detail: '5 则通知或留言，选出每则要表达的意思。',
            focus: CambridgeFocus.reading,
            questions: 5,
          ),
          CambridgePart(
            title: 'Part 2 人物匹配',
            detail: '5 个人的需求，配到 8 则短文里最合适的一则。',
            focus: CambridgeFocus.reading,
            questions: 5,
          ),
          CambridgePart(
            title: 'Part 3 长文选择',
            detail: '一篇长文，考细节、推断和作者态度。',
            focus: CambridgeFocus.reading,
            questions: 5,
          ),
          CambridgePart(
            title: 'Part 4 句子还原',
            detail: '长文抽走 5 句，把句子放回使文章连贯。',
            focus: CambridgeFocus.reading,
            questions: 5,
          ),
          CambridgePart(
            title: 'Part 5 选择填空',
            detail: '短文填空，每空从四个词里选。',
            focus: CambridgeFocus.grammar,
            questions: 6,
          ),
          CambridgePart(
            title: 'Part 6 开放填空',
            detail: '短文 6 个空，每空一个词。',
            focus: CambridgeFocus.grammar,
            questions: 6,
          ),
        ],
      ),
      CambridgePaper(
        title: '写作',
        minutesLabel: '45 分钟',
        questionCount: 2,
        weight: '25%',
        parts: <CambridgePart>[
          CambridgePart(
            title: 'Part 1 回邮件',
            detail: '按邮件和旁注回复，大约 100 词。',
            focus: CambridgeFocus.writing,
            questions: 1,
          ),
          CambridgePart(
            title: 'Part 2 文章或故事',
            detail: '二选一，大约 100 词。',
            focus: CambridgeFocus.writing,
            questions: 1,
          ),
        ],
      ),
      CambridgePaper(
        title: '听力',
        minutesLabel: '约 30 分钟',
        questionCount: 25,
        weight: '25%',
        parts: <CambridgePart>[
          CambridgePart(
            title: 'Part 1 短录音选图',
            detail: '7 段短录音，每段从三张图里选一张。',
            focus: CambridgeFocus.listening,
            questions: 7,
          ),
          CambridgePart(
            title: 'Part 2 短对话选择',
            detail: '6 段短对话，抓住大意再选。',
            focus: CambridgeFocus.listening,
            questions: 6,
          ),
          CambridgePart(
            title: 'Part 3 独白填空',
            detail: '听一个人说话，6 个空，每空一两个词或数字。',
            focus: CambridgeFocus.listening,
            questions: 6,
          ),
          CambridgePart(
            title: 'Part 4 对话选择',
            detail: '听两人对话，做 6 道选择题。',
            focus: CambridgeFocus.listening,
            questions: 6,
          ),
        ],
      ),
      CambridgePaper(
        title: '口语',
        minutesLabel: '约 12 分钟',
        weight: '25%',
        parts: <CambridgePart>[
          CambridgePart(
            title: 'Part 1 与考官交谈',
            detail: '大约 2 分钟，谈自己的生活和兴趣。',
            focus: CambridgeFocus.speaking,
          ),
          CambridgePart(
            title: 'Part 2 描述照片',
            detail: '每人就一张照片说约 1 分钟。',
            focus: CambridgeFocus.speaking,
          ),
          CambridgePart(
            title: 'Part 3 看图讨论',
            detail: '和同伴看着一组图片商量、比较。',
            focus: CambridgeFocus.speaking,
          ),
          CambridgePart(
            title: 'Part 4 延伸讨论',
            detail: '和考官、同伴一起谈 Part 3 的话题。',
            focus: CambridgeFocus.speaking,
          ),
        ],
      ),
    ],
    packs: <CambridgePack>[
      CambridgePack(
        title: 'PET 核心词巧记速练',
        detail: '词书架里可直接打开',
        kind: CambridgePackKind.vocab,
        ready: true,
      ),
      CambridgePack(
        title: '21 天攻克 PET 核心词汇',
        detail: '词书架里可直接打开',
        kind: CambridgePackKind.vocab,
        ready: true,
      ),
      CambridgePack(
        title: '固定搭配',
        detail: '搭配表已登记，抽取后并入词书',
        kind: CambridgePackKind.vocab,
      ),
      CambridgePack(
        title: '真题（校园版）',
        detail: '3 套题目和音频还在抽取',
        kind: CambridgePackKind.paper,
      ),
      CambridgePack(
        title: '模拟题',
        detail: '10 套以上已登记',
        kind: CambridgePackKind.paper,
      ),
      CambridgePack(
        title: '听力音频与视频',
        detail: '已登记，播放走服务器',
        kind: CambridgePackKind.listening,
      ),
      CambridgePack(
        title: '口语资料',
        detail: '更新到 2026-01，视频不进安装包',
        kind: CambridgePackKind.speaking,
      ),
      CambridgePack(
        title: '写作资料',
        detail: '更新到 2026-01，范文抽取后单独入库',
        kind: CambridgePackKind.writing,
      ),
      CambridgePack(
        title: 'PET 网课',
        detail: '40 节以上，视频走服务器',
        kind: CambridgePackKind.course,
      ),
    ],
    writingTasks: <CambridgePractice>[
      CambridgePractice(
        title: '回复一封约 100 词的邮件',
        brief: '朋友请你推荐一个周末去处。谢谢对方，建议一个地方，并问一个问题。',
        targetWords: 100,
        editorPrompt:
            'Your friend asks you to recommend a place for the weekend. '
            'Write an email of about 100 words. '
            'Thank them, suggest one place, and ask one question.',
      ),
      CambridgePractice(
        title: '写一篇约 100 词的短故事',
        brief: '题目：A day I will not forget. 有开头、经过和结尾。',
        targetWords: 100,
        editorPrompt:
            'Write a story of about 100 words. '
            'Title: A day I will not forget. '
            'Include a beginning, what happened, and an ending.',
      ),
    ],
    speakingTasks: <CambridgePractice>[
      CambridgePractice(
        title: '用一分钟描述一张照片',
        brief: '想象照片里有人在公园野餐。说有谁、在做什么、天气怎样。',
      ),
      CambridgePractice(
        title: '和同伴选一个班级活动',
        brief: '在参观博物馆、运动日、烘焙课里选一个，说出理由并问同伴的想法。',
      ),
    ],
  ),
  CambridgeLevel(
    id: CambridgeLevelId.fce,
    code: 'FCE',
    title: 'FCE',
    cefr: 'B2',
    examName: 'B2 First',
    durationLabel: '约 3 小时 30 分',
    wordTargetLabel: '约 6,000 词',
    blurb: '能读长文并控制语法词汇，写 140–190 词，听讲座和访谈。',
    papers: <CambridgePaper>[
      CambridgePaper(
        title: '阅读与语言运用',
        minutesLabel: '75 分钟',
        questionCount: 52,
        weight: '40%',
        parts: <CambridgePart>[
          CambridgePart(
            title: 'Part 1 选择型完形',
            detail: '一篇文章 8 空，每空四个选项，考搭配和词义。',
            focus: CambridgeFocus.grammar,
            questions: 8,
          ),
          CambridgePart(
            title: 'Part 2 开放完形',
            detail: '8 个空，每空一个语法词或小品词。',
            focus: CambridgeFocus.grammar,
            questions: 8,
          ),
          CambridgePart(
            title: 'Part 3 词形转换',
            detail: '给出词根，变成适合空格的形式，共 8 题。',
            focus: CambridgeFocus.grammar,
            questions: 8,
          ),
          CambridgePart(
            title: 'Part 4 关键词改写',
            detail: '用给定词改写句子，6 题，每题 2–5 个词。',
            focus: CambridgeFocus.grammar,
            questions: 6,
          ),
          CambridgePart(
            title: 'Part 5 长文选择',
            detail: '一篇长文，6 道四选一，考细节、态度和推断。',
            focus: CambridgeFocus.reading,
            questions: 6,
          ),
          CambridgePart(
            title: 'Part 6 句子还原',
            detail: '文章抽走 6 句，从 7 句里选回原位。',
            focus: CambridgeFocus.reading,
            questions: 6,
          ),
          CambridgePart(
            title: 'Part 7 多项匹配',
            detail: '一篇长文或几段短文，10 道题找对应信息。',
            focus: CambridgeFocus.reading,
            questions: 10,
          ),
        ],
      ),
      CambridgePaper(
        title: '写作',
        minutesLabel: '80 分钟',
        questionCount: 2,
        weight: '20%',
        parts: <CambridgePart>[
          CambridgePart(
            title: 'Part 1 议论文',
            detail: '必做。140–190 词，回应题目并覆盖给出的要点。',
            focus: CambridgeFocus.writing,
            questions: 1,
          ),
          CambridgePart(
            title: 'Part 2 选做',
            detail: '文章、邮件、评论或报告，140–190 词，选一题。',
            focus: CambridgeFocus.writing,
            questions: 1,
          ),
        ],
      ),
      CambridgePaper(
        title: '听力',
        minutesLabel: '约 40 分钟',
        questionCount: 30,
        weight: '20%',
        parts: <CambridgePart>[
          CambridgePart(
            title: 'Part 1 短篇选择',
            detail: '8 段互不相关的短录音，每段一道三选一。',
            focus: CambridgeFocus.listening,
            questions: 8,
          ),
          CambridgePart(
            title: 'Part 2 句子填空',
            detail: '听一段独白，完成 10 个句子。',
            focus: CambridgeFocus.listening,
            questions: 10,
          ),
          CambridgePart(
            title: 'Part 3 多人匹配',
            detail: '5 位说话人，从 8 个选项里为每人选一个。',
            focus: CambridgeFocus.listening,
            questions: 5,
          ),
          CambridgePart(
            title: 'Part 4 访谈选择',
            detail: '听一段两人访谈，做 7 道选择题。',
            focus: CambridgeFocus.listening,
            questions: 7,
          ),
        ],
      ),
      CambridgePaper(
        title: '口语',
        minutesLabel: '14 分钟',
        weight: '20%',
        parts: <CambridgePart>[
          CambridgePart(
            title: 'Part 1 面试',
            detail: '约 2 分钟，谈个人情况和日常话题。',
            focus: CambridgeFocus.speaking,
          ),
          CambridgePart(
            title: 'Part 2 对比照片',
            detail: '比较两张照片约 1 分钟，同伴再回应约 30 秒。',
            focus: CambridgeFocus.speaking,
          ),
          CambridgePart(
            title: 'Part 3 协作任务',
            detail: '和同伴讨论一个情境，再一起做出决定。',
            focus: CambridgeFocus.speaking,
          ),
          CambridgePart(
            title: 'Part 4 深入讨论',
            detail: '考官就同一话题追问，两人一起展开。',
            focus: CambridgeFocus.speaking,
          ),
        ],
      ),
    ],
    packs: <CambridgePack>[
      CambridgePack(
        title: 'FCE 核心词巧记速练',
        detail: '词书架里可直接打开',
        kind: CambridgePackKind.vocab,
        ready: true,
      ),
      CambridgePack(
        title: '核心词图解与联想',
        detail: '已登记，抽取后并入词书',
        kind: CambridgePackKind.vocab,
      ),
      CambridgePack(
        title: '真题青少版与标准版',
        detail: '各 5 套，题目和音频还在抽取',
        kind: CambridgePackKind.paper,
      ),
      CambridgePack(
        title: '新东方 8 套模拟',
        detail: '已登记',
        kind: CambridgePackKind.paper,
      ),
      CambridgePack(
        title: '听力 1100 句',
        detail: '音频已登记，播放走服务器',
        kind: CambridgePackKind.listening,
      ),
      CambridgePack(
        title: '口语 14 讲',
        detail: '视频课已登记，不进安装包',
        kind: CambridgePackKind.speaking,
      ),
      CambridgePack(
        title: '写作资料',
        detail: '范文抽取后单独入库',
        kind: CambridgePackKind.writing,
      ),
      CambridgePack(
        title: '考场口语写作真题汇总',
        detail: '更新至 2025-10',
        kind: CambridgePackKind.paper,
      ),
      CambridgePack(
        title: 'FCE 视频网课',
        detail: '50 节以上，视频走服务器',
        kind: CambridgePackKind.course,
      ),
    ],
    writingTasks: <CambridgePractice>[
      CambridgePractice(
        title: '写一篇 140–190 词的议论文',
        brief: '有人认为学生只该学将来工作用得到的科目。你是否同意？写出两点理由。',
        targetWords: 140,
        editorPrompt:
            'Some people think students should only study subjects '
            'they will use in a job. Do you agree? '
            'Write an essay of 140–190 words and give two reasons.',
      ),
      CambridgePractice(
        title: '写一篇 140–190 词的推荐文章',
        brief: '给校刊写一篇文章，推荐一座适合周末去的城市，并说明为什么值得去。',
        targetWords: 140,
        editorPrompt:
            'Write an article of 140–190 words for a school magazine. '
            'Recommend a city for a weekend trip '
            'and explain why it is worth visiting.',
      ),
    ],
    speakingTasks: <CambridgePractice>[
      CambridgePractice(
        title: '对比两张学习场景',
        brief: '一张是独自在图书馆，一张是小组讨论。比较异同，并说你更适合哪一种。',
      ),
      CambridgePractice(
        title: '为班级旅行做决定',
        brief: '和同伴从预算、安全和大家是否感兴趣三点里，选出最重要的一点并说明原因。',
      ),
    ],
  ),
];

CambridgeLevel? cambridgeLevelById(String? raw) {
  final String key = (raw ?? '').trim().toLowerCase();
  for (final CambridgeLevel level in kCambridgeLevels) {
    if (level.id.name == key || level.code.toLowerCase() == key) {
      return level;
    }
  }
  return null;
}

CambridgeSkill? cambridgeSkillById(String? raw) {
  final String key = (raw ?? '').trim().toLowerCase();
  for (final CambridgeSkill skill in kCambridgeSkills) {
    if (skill.id.name == key) return skill;
  }
  return null;
}

String cambridgeHubRoute() => '/learn/cambridge';

String cambridgeLevelRoute(CambridgeLevelId id) =>
    '/learn/cambridge/${id.name}';

String cambridgeSkillRoute(CambridgeLevelId level, CambridgeSkillId skill) =>
    '/learn/cambridge/${level.name}/${skill.name}';

/// Curated KET / PET / FCE word books on the syllabus shelf.
const String kCambridgeVocabCatalogPath = '__curated__/cambridge';

String cambridgeVocabCatalogRoute() {
  final String path = Uri.encodeComponent(kCambridgeVocabCatalogPath);
  return '/words/syllabus/catalog?path=$path';
}

List<CambridgePart> cambridgePartsForSkill(
  CambridgeLevel level,
  CambridgeSkillId skill,
) {
  final Set<CambridgeFocus>? focus = switch (skill) {
    CambridgeSkillId.listening => <CambridgeFocus>{CambridgeFocus.listening},
    CambridgeSkillId.speaking => <CambridgeFocus>{CambridgeFocus.speaking},
    CambridgeSkillId.writing => <CambridgeFocus>{CambridgeFocus.writing},
    CambridgeSkillId.papers => null,
    CambridgeSkillId.vocab || CambridgeSkillId.courses => <CambridgeFocus>{},
  };
  if (focus == null) {
    return <CambridgePart>[
      for (final CambridgePaper paper in level.papers) ...paper.parts,
    ];
  }
  return <CambridgePart>[
    for (final CambridgePaper paper in level.papers)
      for (final CambridgePart part in paper.parts)
        if (focus.contains(part.focus)) part,
  ];
}

List<CambridgePack> cambridgePacksForSkill(
  CambridgeLevel level,
  CambridgeSkillId skill,
) {
  final CambridgePackKind kind = switch (skill) {
    CambridgeSkillId.vocab => CambridgePackKind.vocab,
    CambridgeSkillId.papers => CambridgePackKind.paper,
    CambridgeSkillId.listening => CambridgePackKind.listening,
    CambridgeSkillId.speaking => CambridgePackKind.speaking,
    CambridgeSkillId.writing => CambridgePackKind.writing,
    CambridgeSkillId.courses => CambridgePackKind.course,
  };
  return <CambridgePack>[
    for (final CambridgePack pack in level.packs)
      if (pack.kind == kind) pack,
  ];
}

String cambridgeWritingRoute(CambridgePractice task) {
  return Uri(
    path: '/writing',
    queryParameters: <String, String>{
      'title': task.title,
      'prompt': task.editorPrompt,
      'rubric': 'generic',
    },
  ).toString();
}
