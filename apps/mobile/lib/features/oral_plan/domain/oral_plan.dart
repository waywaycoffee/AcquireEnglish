import 'dart:convert';

/// One sentence of a plan day, English + Chinese gloss.
class OralPlanSentence {
  const OralPlanSentence({required this.en, required this.zh});

  factory OralPlanSentence.fromJson(Map<String, dynamic> json) =>
      OralPlanSentence(
        en: '${json['en'] ?? ''}',
        zh: '${json['zh'] ?? ''}',
      );

  final String en;
  final String zh;

  Map<String, dynamic> toJson() => <String, dynamic>{'en': en, 'zh': zh};
}

/// A day is four steps over two sentences: 讲解 → 开口 → 发音重试 → 小测.
class OralPlanDay {
  OralPlanDay({
    required this.index,
    required this.title,
    required this.scenarioId,
    required this.sentences,
    this.doneSteps = const <int>{},
  });

  factory OralPlanDay.fromJson(Map<String, dynamic> json) => OralPlanDay(
        index: (json['index'] as num?)?.toInt() ?? 0,
        title: '${json['title'] ?? ''}',
        scenarioId: '${json['scenarioId'] ?? 'freechat'}',
        sentences: (json['sentences'] as List<dynamic>? ?? const <dynamic>[])
            .whereType<Map<String, dynamic>>()
            .map(OralPlanSentence.fromJson)
            .toList(growable: false),
        doneSteps: (json['doneSteps'] as List<dynamic>? ?? const <dynamic>[])
            .map((dynamic e) => (e as num).toInt())
            .toSet(),
      );

  final int index;
  final String title;
  final String scenarioId;
  final List<OralPlanSentence> sentences;

  /// Step ids already finished: 0 讲解 / 1 开口 / 2 发音 / 3 小测.
  final Set<int> doneSteps;

  bool get isDone => doneSteps.length >= 4;
  int get nextStep {
    for (int i = 0; i < 4; i++) {
      if (!doneSteps.contains(i)) return i;
    }
    return 3;
  }

  String get excerpt =>
      sentences.map((OralPlanSentence s) => s.en).join(' ');

  Map<String, dynamic> toJson() => <String, dynamic>{
        'index': index,
        'title': title,
        'scenarioId': scenarioId,
        'sentences': sentences.map((OralPlanSentence s) => s.toJson()).toList(),
        'doneSteps': doneSteps.toList()..sort(),
      };

  OralPlanDay markDone(int step) => OralPlanDay(
        index: index,
        title: title,
        scenarioId: scenarioId,
        sentences: sentences,
        doneSteps: <int>{...doneSteps, step},
      );
}

/// One week of speaking, kept entirely on this device.
class OralPlan {
  OralPlan({
    required this.goalId,
    required this.goalLabel,
    required this.level,
    required this.createdAt,
    required this.days,
  });

  factory OralPlan.fromJson(Map<String, dynamic> json) => OralPlan(
        goalId: '${json['goalId'] ?? 'daily'}',
        goalLabel: '${json['goalLabel'] ?? ''}',
        level: '${json['level'] ?? 'A2'}',
        createdAt:
            DateTime.tryParse('${json['createdAt'] ?? ''}') ?? DateTime.now(),
        days: (json['days'] as List<dynamic>? ?? const <dynamic>[])
            .whereType<Map<String, dynamic>>()
            .map(OralPlanDay.fromJson)
            .toList(growable: false),
      );

  static OralPlan? tryDecode(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      final OralPlan plan = OralPlan.fromJson(decoded);
      return plan.days.length == 7 ? plan : null;
    } catch (_) {
      return null;
    }
  }

  final String goalId;
  final String goalLabel;
  final String level;
  final DateTime createdAt;
  final List<OralPlanDay> days;

  int get doneDays => days.where((OralPlanDay d) => d.isDone).length;

  /// The day the learner should open now: first unfinished, else the last.
  OralPlanDay get today {
    for (final OralPlanDay day in days) {
      if (!day.isDone) return day;
    }
    return days.last;
  }

  String encode() => jsonEncode(toJson());

  Map<String, dynamic> toJson() => <String, dynamic>{
        'goalId': goalId,
        'goalLabel': goalLabel,
        'level': level,
        'createdAt': createdAt.toIso8601String(),
        'days': days.map((OralPlanDay d) => d.toJson()).toList(),
      };

  OralPlan withDay(OralPlanDay day) => OralPlan(
        goalId: goalId,
        goalLabel: goalLabel,
        level: level,
        createdAt: createdAt,
        days: days
            .map((OralPlanDay d) => d.index == day.index ? day : d)
            .toList(growable: false),
      );
}

class OralPlanGoal {
  const OralPlanGoal({
    required this.id,
    required this.label,
    required this.scenarioId,
    required this.days,
  });

  final String id;
  final String label;
  final String scenarioId;

  /// Seven [title, en1, zh1, en2, zh2] rows.
  final List<List<String>> days;
}

const List<OralPlanGoal> kOralPlanGoals = <OralPlanGoal>[
  OralPlanGoal(
    id: 'travel',
    label: '旅行',
    scenarioId: 'hotel',
    days: <List<String>>[
      <String>['机场入境', 'Where can I pick up my luggage?', '我在哪里取行李？', 'I have a connecting flight to Rome.', '我要转机去罗马。'],
      <String>['酒店入住', 'I have a reservation under the name Li.', '我有李姓的预订。', 'Could I get a room away from the street?', '能给我一间不临街的房间吗？'],
      <String>['问路', 'How do I get to the train station from here?', '从这里怎么去火车站？', 'Is it faster to walk or take the metro?', '走过去快还是坐地铁快？'],
      <String>['点餐', 'Could I see the menu, please?', '可以看一下菜单吗？', 'I will have the same as the table next to us.', '我要和旁边那桌一样的。'],
      <String>['购物与退税', 'Does this price include tax?', '这个价格含税吗？', 'Can I get a receipt for the tax refund?', '能给我一张退税用的收据吗？'],
      <String>['突发状况', 'I think I left my bag on the bus.', '我好像把包落在公交上了。', 'Is there a pharmacy open tonight?', '今晚有开门的药店吗？'],
      <String>['告别', 'Thanks for showing me around today.', '谢谢你今天带我逛。', 'I would love to come back in autumn.', '我很想秋天再来。'],
    ],
  ),
  OralPlanGoal(
    id: 'workplace',
    label: '职场',
    scenarioId: 'opinion_b1',
    days: <List<String>>[
      <String>['自我介绍', 'I look after the mobile app on the product team.', '我在产品组负责这个 App。', 'I have been in this role for about three years.', '我做这个岗位大约三年了。'],
      <String>['开会开场', 'Shall we start with the numbers from last week?', '我们先看上个月的数据好吗？', 'I would like to hear from the support side first.', '我想先听听客服那边的意见。'],
      <String>['表达不同意见', 'I see it a bit differently.', '我的看法有点不同。', 'Can we test that assumption before we commit?', '能不能先验证这个假设再定？'],
      <String>['汇报进度', 'We are on track for the end of the month.', '月底上线应该没问题。', 'One thing is still blocking the release.', '还有一件事卡着发布。'],
      <String>['请求协助', 'Could you take a look at this when you have a minute?', '你有空时能看一下这个吗？', 'I need someone to review the copy.', '我需要有人帮我看一下文案。'],
      <String>['一对一', 'I would like more ownership of the roadmap.', '我希望在路线图上有更多主导权。', 'What would I need to show to get there?', '我需要做到什么才能拿到？'],
      <String>['面试与述职', 'The project I am proudest of cut support tickets by a third.', '我最自豪的项目把客服工单降了三分之一。', 'I would like to move into a role with more customer contact.', '我想转到更贴近客户的岗位。'],
    ],
  ),
  OralPlanGoal(
    id: 'daily',
    label: '日常',
    scenarioId: 'weekend',
    days: <List<String>>[
      <String>['寒暄', 'How is your week going so far?', '这周过得怎么样？', 'I have been meaning to ask you about that trip.', '我一直想问你那趟旅行的事。'],
      <String>['约人', 'Are you free for coffee on Thursday?', '周四有空喝咖啡吗？', 'Let us meet at the one near the park.', '我们在公园旁边那家见吧。'],
      <String>['聊计划', 'I am thinking of running a half marathon next year.', '我在考虑明年跑半马。', 'I will start with three short runs a week.', '我先从每周三次短跑开始。'],
      <String>['邻里', 'The package for you arrived this morning.', '你的包裹今早到了。', 'Could you keep the noise down after ten?', '十点以后能小声一点吗？'],
      <String>['身体不舒服', 'I have had a sore throat since Monday.', '我从周一开始喉咙痛。', 'Should I come back if it does not improve?', '如果没好转要再来吗？'],
      <String>['客服电话', 'My card keeps getting declined online.', '我的卡在网上总被拒。', 'Could you check whether the payment went through?', '能帮我查一下这笔付款成功了吗？'],
      <String>['周末', 'We ended up staying in and watching a film.', '我们最后在家看了部电影。', 'What did you get up to at the weekend?', '你周末做了什么？'],
    ],
  ),
  OralPlanGoal(
    id: 'drama',
    label: '影视',
    scenarioId: 'episode_story',
    days: <List<String>>[
      <String>['开场与人物', 'Who is the woman in the red coat?', '穿红大衣的女人是谁？', 'She seems to know more than she says.', '她好像知道得比她说的多。'],
      <String>['冲突', 'You had no right to decide that for me.', '你没有权利替我决定。', 'I was trying to protect you.', '我只是想保护你。'],
      <String>['转折', 'It turns out the letter was never sent.', '结果那封信根本没寄出去。', 'That changes everything.', '那一切都不一样了。'],
      <String>['情绪', 'I am not angry, I am just tired of guessing.', '我不是生气，我只是不想再猜了。', 'Then say what you actually want.', '那你就说你到底想要什么。'],
      <String>['推理', 'He must have known about the deal.', '他肯定知道那笔交易。', 'Unless someone else signed for him.', '除非是别人替他签的字。'],
      <String>['高潮', 'If you walk out now, do not come back.', '你现在走出去就别回来。', 'I never asked you to stay.', '我从来没让你留下。'],
      <String>['评价', 'I did not see that ending coming.', '那个结局我完全没想到。', 'The last scene made the whole series work.', '最后一场戏撑起了整部剧。'],
    ],
  ),
];

OralPlanGoal oralPlanGoalById(String id) => kOralPlanGoals.firstWhere(
      (OralPlanGoal goal) => goal.id == id,
      orElse: () => kOralPlanGoals.first,
    );

/// Builds the week for [goalId] at [level]; content is local, no network.
OralPlan buildOralPlan({
  required String goalId,
  required String level,
  DateTime? now,
}) {
  final OralPlanGoal goal = oralPlanGoalById(goalId);
  final List<OralPlanDay> days = <OralPlanDay>[];
  for (int i = 0; i < goal.days.length; i++) {
    final List<String> row = goal.days[i];
    days.add(
      OralPlanDay(
        index: i,
        title: '第${i + 1}天 · ${row[0]}',
        scenarioId: goal.scenarioId,
        sentences: <OralPlanSentence>[
          OralPlanSentence(en: row[1], zh: row[2]),
          OralPlanSentence(en: row[3], zh: row[4]),
        ],
      ),
    );
  }
  return OralPlan(
    goalId: goal.id,
    goalLabel: goal.label,
    level: level,
    createdAt: now ?? DateTime.now(),
    days: days,
  );
}

/// One fill-in-the-blank question built from a plan sentence — the day's 小测.
class OralPlanQuizQuestion {
  const OralPlanQuizQuestion({
    required this.prompt,
    required this.answer,
    required this.options,
    required this.sentenceEn,
  });

  final String prompt;
  final String answer;
  final List<String> options;
  final String sentenceEn;
}

List<OralPlanQuizQuestion> buildOralPlanQuiz(List<OralPlanSentence> sentences) {
  final List<String> pool = <String>[
    for (final OralPlanSentence s in sentences)
      ...s.en
          .toLowerCase()
          .replaceAll(RegExp(r"[^a-z' ]"), ' ')
          .split(' ')
          .where((String w) => w.length >= 4),
  ];
  final List<OralPlanQuizQuestion> questions = <OralPlanQuizQuestion>[];
  for (final OralPlanSentence sentence in sentences) {
    final List<RegExpMatch> words = RegExp(r"[A-Za-z']+")
        .allMatches(sentence.en)
        .toList(growable: false);
    if (words.length < 4) continue;
    final RegExpMatch target = words.reduce(
      (RegExpMatch a, RegExpMatch b) => b.group(0)!.length > a.group(0)!.length
          ? b
          : a,
    );
    final String answer = target.group(0)!;
    final List<String> distractors = pool
        .where(
          (String w) =>
              w != answer.toLowerCase() &&
              !sentence.en.toLowerCase().contains(RegExp('\\b$w\\b')),
        )
        .toSet()
        .take(2)
        .toList(growable: false);
    final List<String> options = <String>[answer, ...distractors]
      ..sort();
    questions.add(
      OralPlanQuizQuestion(
        prompt: sentence.en.replaceRange(
          target.start,
          target.end,
          '_' * answer.length,
        ),
        answer: answer,
        options: options,
        sentenceEn: sentence.en,
      ),
    );
  }
  return questions;
}