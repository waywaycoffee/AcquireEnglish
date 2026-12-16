class TeachingExample {
  const TeachingExample(
    this.id,
    this.line,
    this.zh,
    this.scene,
    this.level,
    this.trigger,
    this.action,
  );
  final String id, line, zh, scene, level, trigger, action;
  String get english => line.replaceAll(RegExp(r'[\[\]]'), '');
  String get blank => line.replaceAll(RegExp(r'\[[^\]]+\]'), '____');
}

class FamilyStep {
  const FamilyStep(
    this.title,
    this.goal,
    this.hint, {
    this.say = '',
    this.responses = const [],
    this.follow = '',
    this.action = '',
  });
  final String title, goal, hint, say, follow, action;
  final List<String> responses;
}

class TeachingSkill {
  const TeachingSkill(
    this.id,
    this.pattern,
    this.examples,
    this.phases, {
    this.guide = const [],
  });
  final List<String> guide;
  final String id, pattern;
  final List<TeachingExample> examples;
  final List<FamilyStep> phases;
  static TeachingSkill? read(Object? raw, String phrase) {
    if (raw == null) return null;
    String text(Object? v) {
      if (v is! String || v.trim().isEmpty || v.length > 300)
        throw const FormatException('Invalid skill field');
      return v;
    }

    if (raw is! Map ||
        raw['schema'] != 1 ||
        raw['target'] != phrase ||
        raw['examples'] is! List ||
        raw['phases'] is! List)
      throw const FormatException('Invalid skill');
    final rows = <TeachingExample>[];
    final phases = <FamilyStep>[];
    for (final item in raw['examples'] as List) {
      if (item is! Map) throw const FormatException('Invalid example');
      final x = TeachingExample(
        text(item['id']),
        text(item['line']),
        text(item['zh']),
        text(item['scene']),
        text(item['level']),
        text(item['trigger']),
        text(item['action']),
      );
      final marks = RegExp(r'\[([^\[\]]+)\]').allMatches(x.line).toList();
      if (marks.isEmpty ||
          marks.map((m) => m[1]).join(' ').toLowerCase() != phrase ||
          RegExp(r'[\[\]]').hasMatch(x.blank) ||
          !{'A1', 'A2', 'B1', 'B2', 'C1', 'C2'}.contains(x.level))
        throw const FormatException('Invalid exercise');
      rows.add(x);
    }
    if (rows.length != 8 ||
        rows.map((r) => r.id).toSet().length != 8 ||
        rows.map((r) => r.english.toLowerCase()).toSet().length != 8 ||
        rows.map((r) => r.scene).toSet().length < 3 ||
        rows.map((r) => r.level).toSet().length < 2)
      throw const FormatException('Incomplete set');
    if ((raw['phases'] as List).length != 4)
      throw const FormatException('Missing phases');
    for (final p in raw['phases'] as List) {
      final i = phases.length * 2;
      if (p is! Map ||
          p['exampleIds'] is! List ||
          (p['exampleIds'] as List).length != 2 ||
          p['exampleIds'][0] != rows[i].id ||
          p['exampleIds'][1] != rows[i + 1].id)
        throw const FormatException('Phase binding');
      final replies = p['responses'];
      if (replies != null && replies is! List)
        throw const FormatException('Replies');
      phases.add(
        FamilyStep(
          text(p['title']),
          text(p['goal']),
          text(p['hint']),
          say: p['say'] == null ? '' : text(p['say']),
          action: p['action'] == null ? '' : text(p['action']),
          follow: p['follow'] == null ? '' : text(p['follow']),
          responses: replies == null
              ? const []
              : (replies as List).map(text).toList(),
        ),
      );
    }
    if (raw['core'] != null &&
        (raw['variants'] is! List ||
            (raw['variants'] as List).length < 2 ||
            phases.any(
              (p) =>
                  p.responses.length < 2 ||
                  p.action.isEmpty ||
                  p.say.isEmpty ||
                  p.follow.isEmpty,
            ))) {
      throw const FormatException('Incomplete family script');
    }
    return TeachingSkill(
      text(raw['skillId']),
      text(raw['pattern']),
      List.unmodifiable(rows),
      List.unmodifiable(phases),
      guide: raw['core'] == null
          ? const []
          : [
              for (final key in [
                'trigger',
                'core',
                'pronunciation',
                'parentTip',
                'slot',
              ])
                text(raw[key]),
              if (raw['variants'] is List)
                ...(raw['variants'] as List).map(text)
              else
                throw const FormatException('Variants'),
            ],
    );
  }
}

const walkSkill = TeachingSkill(
  'walk',
  'take a walk · go for a walk',
  [
    TeachingExample(
      'w1',
      "Let's [take a walk] together.",
      '我们一起散步吧。',
      '家庭',
      'A1',
      '饭后收好碗筷',
      '指向鞋柜',
    ),
    TeachingExample(
      'w2',
      'Can we [take a walk] now?',
      '现在能去散步吗？',
      '家庭',
      'A1',
      '想出门时',
      '拿起鞋子',
    ),
    TeachingExample(
      'w3',
      'We [take a walk] after lunch.',
      '我们午饭后散步。',
      '校园',
      'A1',
      '午饭后',
      '指向操场',
    ),
    TeachingExample(
      'w4',
      "Let's [take a walk] by the lake.",
      '去湖边散步吧。',
      '自然',
      'A1',
      '看见湖时',
      '指向湖边小路',
    ),
    TeachingExample(
      'w5',
      'Shall we [take a walk] in the park?',
      '我们去公园散散步好吗？',
      '出行',
      'A2',
      '选路线时',
      '用手指比出两条路',
    ),
    TeachingExample(
      'w6',
      'I like to [take a walk] with my friends.',
      '我喜欢和朋友散步。',
      '友谊',
      'A2',
      '遇到朋友时',
      '招手',
    ),
    TeachingExample(
      'w7',
      'Where do you usually [take a walk]?',
      '你通常在哪里散步？',
      '出行',
      'A2',
      '经过路口',
      '指向熟悉的方向',
    ),
    TeachingExample(
      'w8',
      'Can we [take a walk] again tomorrow?',
      '我们明天还能散步吗？',
      '家庭',
      'A2',
      '回到家时',
      '指日历上的明天',
    ),
  ],
  [
    FamilyStep(
      '出门',
      '听懂',
      '点头或用中文回答也可以',
      say: "Let's go for a walk. Wanna come?",
      action: '拿起鞋子，招招手，等孩子回应',
      responses: [
        '点头',
        'OK.',
        "I'm coming.",
        'Wait a minute.',
        'Can we bring the ball?',
      ],
      follow: "Sure. Let's put on our shoes. Hold my hand.",
    ),
    FamilyStep(
      '观察',
      '跟读',
      '孩子愿意再跟读',
      say: 'Look, a bird! What do you see?',
      action: '顺着孩子的视线指向树枝',
      responses: ['指一指', 'A bird!'],
      follow: "Yes! It's in the tree.",
    ),
    FamilyStep(
      '选路线',
      '替换',
      '让孩子选地点',
      say: 'Where should we go?',
      action: '停下来，指向公园和家的方向',
      responses: ['How about the park?', 'Home, please.'],
      follow: "Let's go to the park. / Let's go home.",
    ),
    FamilyStep(
      '回家',
      '对话',
      '交换角色',
      say: 'Are you tired?',
      action: '放慢脚步，牵起手',
      responses: ["I'm tired.", 'A little.'],
      follow: "Let's go home. That was a nice walk.",
    ),
  ],
  guide: [
    '饭后，天气适合出门时',
    "Let's go for a walk.",
    "Let's | go for a walk，for 轻读。",
    "先说再示范，接住中文回应，不急着纠音。",
    "Let's + 动作",
    "Let's go outside.",
    "Let's take a walk.",
    "Let's go to the park.",
  ],
);
