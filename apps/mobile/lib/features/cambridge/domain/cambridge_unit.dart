import 'cambridge_catalog.dart';
import 'cambridge_mock.dart';
import 'cambridge_video_lesson.dart';

class CourseStep {
  const CourseStep(
    this.video,
    this.seconds,
    this.goal,
    this.tip,
    this.prompt,
    this.example,
    this.repair,
    this.review,
    this.exam,
  );
  final CambridgeVideoLesson video;
  final int seconds;
  final String goal, tip, prompt, example;
  final MockItem repair, exam;
  final List<MockItem> review;
  String get id => video.id;
  String get title => video.quiz.lesson;
  // Checked against the original media. Re-time these when a recording changes.
  (int, String) get exampleAt => switch (id) {
    'complete.ket.01' => (693, '看家谱辨认亲属'),
    'complete.ket.02' => (858, '用一般现在时介绍人物'),
    'complete.ket.03' => (993, '阅读匹配与人物线索'),
    'complete.pet.01' => (1249, '听出转折后的真实感受'),
    'complete.pet.02' => (940, '阅读选词'),
    'complete.pet.03' => (640, '一般现在时的形式'),
    'complete.pet.04' => (795, '可数与不可数名词'),
    'complete.pet.05' => (640, '扩展口语回答'),
    'complete.pet.06' => (925, '回复邮件示例'),
    _ => (0, '从头学习'),
  };
}

List<CourseStep> firstUnit(CambridgeLevelId id) => _steps
    .where((CourseStep step) => step.id.startsWith('complete.${id.name}.'))
    .toList();

final List<CourseStep> _steps = <CourseStep>[
  CourseStep(
    videoLessons[CambridgeLevelId.ket]!,
    1681,
    '用英语介绍一位家人，说明你们的关系。',
    '先画两代人的关系图。先看是谁的亲属，再看同辈还是长辈。例如 my dad’s sister 是我的 aunt。',
    '说一说你的家人，并写下其中两句。',
    'This is my cousin Lily. Her dad is my uncle.',
    const MockItem(
      'My sister has a son. He is my …',
      <String>['uncle', 'nephew', 'cousin'],
      1,
      '兄弟姐妹的儿子是 nephew。',
    ),
    const <MockItem>[
      MockItem(
        'My father and Alex have the same mother. Alex is my father’s brother. Alex is my …',
        <String>['uncle', 'grandfather', 'cousin'],
        0,
        '爸爸的兄弟是 uncle。',
      ),
      MockItem(
        'Ella is Dad’s sister. I play with her daughter Mia. Mia is my …',
        <String>['sister', 'niece', 'cousin'],
        2,
        '姑姑的女儿是你的 cousin。',
      ),
    ],
    const MockItem(
      'Sam is my mum’s father. I am a girl. I am Sam’s …',
      <String>['aunt', 'granddaughter', 'daughter'],
      1,
      '妈妈的父亲是外公，向下两代是 granddaughter。',
    ),
  ),
  CourseStep(
    const CambridgeVideoLesson(
      'complete.ket.02',
      'ket02. present simple',
      MockPaper('日常活动与频率', <MockItem>[
        MockItem(
          'My sister ___ to school every day.',
          <String>['walk', 'walks', 'walking'],
          1,
          '单数第三人称用 walks。',
        ),
        MockItem(
          'Which sentence is natural?',
          <String>[
            'She often is at home always.',
            'She often visits Nan.',
            'She visits often Nan.',
          ],
          1,
          'often 放在普通动词 visits 前。',
        ),
        MockItem(
          '“I play tennis on Tuesdays and Fridays.” How often?',
          <String>['Twice a week', 'Once a week', 'Every day'],
          0,
          '数出两个不同的日子。',
        ),
      ]),
    ),
    2086,
    '读懂日常安排，说明家人多久做一次活动。',
    '一般现在时描述习惯。he、she 作主语时注意动词词尾。频率副词通常放在普通动词前、be 动词后。',
    '写两句家人的日常安排，至少用一个频率副词。',
    'Dad usually cooks dinner. He is never late.',
    const MockItem(
      'Ben ___ his teeth after breakfast.',
      <String>['brush', 'brushing', 'brushes'],
      2,
      'brush 的第三人称单数加 es。',
    ),
    const <MockItem>[
      MockItem(
        'My cousins ___ near the park.',
        <String>['lives', 'live', 'living'],
        1,
        'cousins 是复数，动词用原形。',
      ),
      MockItem(
        'Choose the usual word order.',
        <String>[
          'I am usually tired.',
          'I tired am usually.',
          'I am tired usually always.',
        ],
        0,
        'usually 通常放在 am 后。',
      ),
    ],
    const MockItem(
      '“We visit Gran every other Sunday.” Which is closest?',
      <String>['Twice a week', 'Once a month', 'Once every two weeks'],
      2,
      'every other Sunday 表示隔周的星期日。',
    ),
  ),
  CourseStep(
    const CambridgeVideoLesson(
      'complete.ket.03',
      'ket03. speaking part1',
      MockPaper('人物匹配、问答与邀请邮件', <MockItem>[
        MockItem(
          'Amy plays tennis. Ben teaches his sister to play the piano. Ella listens to music. Who helps someone learn an instrument?',
          <String>['Amy', 'Ben', 'Ella'],
          1,
          'teaches his sister 对应 helps someone learn。只听音乐不等于教乐器。',
        ),
        MockItem(
          'Which line invites someone?',
          <String>[
            'Would you like to come with me?',
            'I went home.',
            'It is my bag.',
          ],
          0,
          'Would you like to …? 可以发出邀请。',
        ),
        MockItem(
          'Include time, place and activity. “Meet at the pool at ten.” What is missing?',
          <String>['Place', 'Time', 'Activity'],
          2,
          '写出具体要做什么，例如 go swimming。',
        ),
      ]),
    ),
    2411,
    '匹配人物信息，口头回答个人问题，再写一封包含时间、地点和活动的短邮件。',
    '人物匹配先找每个人的不同特征。再看问词，when 要时间，where 要地点。写邮件时把三项要求各写成一句，最后检查是否回答了每一项。',
    '先口头邀请朋友，再写至少 25 个英文单词，说明见面时间、地点和活动。',
    'Hi Tom, can you meet me at two on Saturday outside the library? We can choose some books together and then have an ice cream. See you soon!',
    const MockItem(
      '“When shall we meet?”',
      <String>['At noon.', 'At the café.', 'By bus.'],
      0,
      'when 对应时间。',
    ),
    const <MockItem>[
      MockItem(
        '“How do you get to school?”',
        <String>['On Monday.', 'By bike.', 'In town.'],
        1,
        'how 在这里问交通方式。',
      ),
      MockItem(
        '“Let’s play chess at my house.” Which detail should you add to say when?',
        <String>['My brother', 'The kitchen', 'After lunch'],
        2,
        'after lunch 给出了时间。',
      ),
    ],
    const MockItem(
      'Which message includes a place, time and activity?',
      <String>[
        'Let’s meet after school.',
        'Let’s draw at the park at four.',
        'Let’s go to the park.',
      ],
      1,
      'draw、park 和 four 分别给出活动、地点和时间。',
    ),
  ),
  CourseStep(
    videoLessons[CambridgeLevelId.pet]!,
    3044,
    '留意转折后的最终决定，辨别时间介词。',
    '听到原先的打算时先别选。圈出 but、instead 或 actually 后的行动。时间点用 at，星期用 on。',
    '用两句英语说明原来的安排和最后的变化。',
    'We planned to meet on Friday. Instead we met at noon on Saturday.',
    const MockItem(
      '“I was going to call, but I sent a text instead.” What did the speaker do?',
      <String>['Called', 'Sent a message', 'Wrote a letter'],
      1,
      'instead 标出替代原计划的行为。',
    ),
    const <MockItem>[
      MockItem(
        '“We could skate. Actually, let’s swim.” What is the final suggestion?',
        <String>['Skating', 'Walking', 'Swimming'],
        2,
        'actually 后的 swim 才是最终提议。',
      ),
      MockItem(
        'The club meets ___ Fridays ___ six.',
        <String>['on / at', 'at / in', 'in / on'],
        0,
        '星期用 on，具体钟点用 at。',
      ),
    ],
    const MockItem(
      '“I wanted the train, but it was cancelled, so I booked a coach.” What was booked?',
      <String>['A flight', 'A coach', 'A train'],
      1,
      'booked 表示落实的决定。',
    ),
  ),
  CourseStep(
    const CambridgeVideoLesson(
      'complete.pet.02',
      '002 pet2. frequency',
      MockPaper('频率副词与阅读选词', <MockItem>[
        MockItem(
          'Leo is very busy. He ___ ever goes to the cinema.',
          <String>['hardly', 'usually', 'always'],
          0,
          'hardly ever 是固定搭配。',
        ),
        MockItem(
          'Please ___ attention to the last line.',
          <String>['make', 'pay', 'give up'],
          1,
          'pay attention to 表示注意。',
        ),
        MockItem(
          'I ___ my homework before dinner every day.',
          <String>['make', 'take', 'do'],
          2,
          '做作业用 do homework。',
        ),
      ]),
    ),
    2284,
    '依据上下文、搭配和频率判断缺词。',
    '先不看选项，推断意思。再看空格左右的固定搭配。hardly ever 意为几乎从不，不能等同于 often。',
    '写一段周末活动介绍，使用两个不同的频率表达。',
    'I often cycle on Sundays, but I hardly ever go out when it rains.',
    const MockItem(
      'Anna ___ misses a class. She attends almost every one.',
      <String>['often', 'rarely', 'always'],
      1,
      'almost every one 说明她很少缺课。',
    ),
    const <MockItem>[
      MockItem(
        'We ___ part in the school play each year.',
        <String>['take', 'do', 'get'],
        0,
        'take part in 意为参加。',
      ),
      MockItem(
        'I usually ___ the bus, but I sometimes walk.',
        <String>['get on with', 'make', 'catch'],
        2,
        'catch the bus 表示赶上或搭乘公交车。',
      ),
    ],
    const MockItem(
      'The café is ___ empty. There are people there almost every time I go.',
      <String>['usually', 'seldom', 'always'],
      1,
      '几乎总有人，说明很少空着。',
    ),
  ),
  CourseStep(
    const CambridgeVideoLesson(
      'complete.pet.03',
      '003 pet3 present simple',
      MockPaper('一般现在时和现在进行时', <MockItem>[
        MockItem(
          'Look! The dog ___ across the road.',
          <String>['runs', 'is running', 'run'],
          1,
          'Look 提示现在正在发生。',
        ),
        MockItem(
          'Nina normally ___ a uniform to school.',
          <String>['wears', 'wear', 'is wear'],
          0,
          'normally 提示习惯，Nina 是第三人称单数。',
        ),
        MockItem(
          'I ___ what you mean.',
          <String>['am knowing', 'knows', 'know'],
          2,
          'know 通常表示状态。',
        ),
      ]),
    ),
    1556,
    '区分长期习惯和正在发生的临时变化。',
    '先找时间线索。习惯用一般现在时，临时行为用 be 加动词 ing。know 等状态动词通常用一般现在时。',
    '用 usually 和 this week 对比你的两种上学方式。',
    'I usually walk to school. This week I am taking the bus because my foot hurts.',
    const MockItem(
      'This month, I ___ with my aunt while our flat is repaired.',
      <String>['am staying', 'stay every year', 'stays'],
      0,
      '暂时的居住安排用现在进行时。',
    ),
    const <MockItem>[
      MockItem(
        'He ___ in a bank, but today he ___ at home.',
        <String>['work / is staying', 'works / is staying', 'is work / stays'],
        1,
        '职业相对固定，今天的行为是临时的。',
      ),
      MockItem(
        'Quiet! The baby ___.',
        <String>['sleep', 'sleeps every night', 'is sleeping'],
        2,
        '要求安静是因为此时正在睡觉。',
      ),
    ],
    const MockItem(
      'Which describes a routine?',
      <String>[
        'She trains on Mondays.',
        'She is training right now.',
        'She is training this afternoon only.',
      ],
      0,
      'on Mondays 指重复发生的活动。',
    ),
  ),
  CourseStep(
    const CambridgeVideoLesson(
      'complete.pet.04',
      '004 pet4 vocab',
      MockPaper('数量表达与名词搭配', <MockItem>[
        MockItem(
          'How ___ luggage can we take?',
          <String>['many', 'much', 'few'],
          1,
          'luggage 为不可数名词。',
        ),
        MockItem(
          'We have ___ chairs left, so three more people can sit down.',
          <String>['a few', 'a little', 'much'],
          0,
          'chairs 为可数复数，还有一些。',
        ),
        MockItem(
          'There is very ___ water left. We need more.',
          <String>['few', 'many', 'little'],
          2,
          'water 不可数，very little 表示很少。',
        ),
      ]),
    ),
    1932,
    '根据名词可数性和语境表达数量。',
    '可数名词复数用 many、a few，不可数用 much、a little。few 和 little 强调不够，带 a 时强调还有一些。',
    '写下野餐前还缺什么，分别用一个可数名词和不可数名词。',
    'We have a few apples but very little bread. Could you bring some?',
    const MockItem(
      'How ___ books did you borrow?',
      <String>['much', 'many', 'a little'],
      1,
      'books 是可数复数。',
    ),
    const <MockItem>[
      MockItem(
        'Could I have ___ advice?',
        <String>['a few', 'many', 'a little'],
        2,
        'advice 在这里不可数。',
      ),
      MockItem(
        '___ people came, so the hall looked almost empty.',
        <String>['Few', 'A lot of', 'Much'],
        0,
        'almost empty 暗示到场人数很少。',
      ),
    ],
    const MockItem(
      'There is ___ milk left, enough for a cup of tea.',
      <String>['a few', 'a little', 'many'],
      1,
      'milk 不可数，enough 说明还有一些。',
    ),
  ),
  CourseStep(
    const CambridgeVideoLesson(
      'complete.pet.05',
      '005 pet5 speaking',
      MockPaper('个人访谈与方位介词', <MockItem>[
        MockItem(
          'The café is ___ the bank and the cinema.',
          <String>['between', 'opposite to', 'amongst of'],
          0,
          'between A and B 指两个参照物之间。',
        ),
        MockItem(
          '“Why do you like your town?”',
          <String>[
            'On Fridays.',
            'Because it has lovely parks.',
            'Ten minutes away.',
          ],
          1,
          'why 需要理由。',
        ),
        MockItem(
          'The shop faces the station across the street. It is ___ the station.',
          <String>['inside', 'behind', 'opposite'],
          2,
          '隔街相对用 opposite。',
        ),
      ]),
    ),
    1560,
    '给出明确回答，补充理由，并准确描述地点。',
    '先回答问题，再用 because 或 for example 补充原因或例子。between 需要两个参照物，opposite 表示在对面，next to 表示紧挨。',
    '用三句话介绍最喜欢的社区地点，包含方位和喜欢的原因。',
    'I like the sports centre. It is opposite the library. I go there because the pool is quiet.',
    const MockItem(
      'The post office is right beside the bank. Choose a synonym for beside.',
      <String>['next to', 'far from', 'under'],
      0,
      'beside 表示紧挨。',
    ),
    const <MockItem>[
      MockItem(
        'Which answer develops “What do you do after school?”',
        <String>[
          'Yes.',
          'I practise guitar because I love music.',
          'At my school.',
        ],
        1,
        '先说明活动，再解释原因。',
      ),
      MockItem(
        'The ball is lower than the table and directly beneath it. Where is it?',
        <String>['On it', 'Above it', 'Under it'],
        2,
        'beneath 与 under 近义。',
      ),
    ],
    const MockItem(
      'The pool is between the park ___ the library.',
      <String>['and', 'with', 'or else'],
      0,
      'between 与 and 配对。',
    ),
  ),
  CourseStep(
    const CambridgeVideoLesson(
      'complete.pet.06',
      '006 pet6. writing',
      MockPaper('回复邮件与逐点检查', <MockItem>[
        MockItem(
          'A friend asks for a suggestion. Which reply fits?',
          <String>[
            'How about taking a picnic?',
            'I used to live here.',
            'The train was late.',
          ],
          0,
          'How about 后面用动词 ing。',
        ),
        MockItem(
          'Which line declines politely and offers an alternative?',
          <String>[
            'Never.',
            'I can’t on Friday, but Saturday works.',
            'I saw a film.',
          ],
          1,
          '先拒绝再给可行时间。',
        ),
        MockItem(
          'You accepted and explained how you will travel. Your friend also asked what to bring. What is missing?',
          <String>['A greeting', 'Your travel plans', 'An item to bring'],
          2,
          '逐项对照来信，补上物品。',
        ),
      ]),
    ),
    2252,
    '回应来信中的每个请求，连接想法，保持朋友间的语气。',
    '把来信中的请求列成清单，逐条回应。提出建议用 How about 加动词 ing，拒绝时说明原因并提出替代方案。',
    '给朋友 Alex 写一封约 100 词的邮件。回复周末邀请，说明交通方式、建议活动，并询问要带什么。',
    'Hi Alex, thanks for inviting me! Saturday sounds great. I can catch the bus after breakfast. How about exploring the new nature trail together? Is there anything I should bring? See you soon!',
    const MockItem(
      'Which ending suits an email to a close friend?',
      <String>[
        'See you soon!',
        'Dear Sir or Madam,',
        'To whom it may concern,',
      ],
      0,
      '朋友之间可用自然、轻松的结尾。',
    ),
    const <MockItem>[
      MockItem(
        'Choose a correct suggestion.',
        <String>[
          'How about meet early?',
          'How about meeting early?',
          'How about to meet early?',
        ],
        1,
        '介词 about 后接动词 ing。',
      ),
      MockItem(
        '“Can you make it on Sunday?” Which reply answers directly?',
        <String>[
          'It is near my house.',
          'I like riding.',
          'Yes, I’m free after lunch.',
        ],
        2,
        'make it 在此表示能否赴约。',
      ),
    ],
    const MockItem(
      'Complete the reason. “I’d prefer the train ___ it is faster.”',
      <String>['because', 'although', 'unless'],
      0,
      'because 后给出原因。',
    ),
  ),
];
