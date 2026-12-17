import 'cambridge_catalog.dart';

class MockItem {
  const MockItem(
    this.prompt,
    this.options,
    this.key,
    this.reason, [
    this.audio = '',
  ]);
  final String prompt;
  final List<String> options;
  final int key;
  final String reason;
  final String audio;
  bool get listening => audio.isNotEmpty;
}

class MockPaper {
  const MockPaper(this.lesson, this.items);
  final String lesson;
  final List<MockItem> items;
  List<int> missed(List<int?> answers) => [
    for (int i = 0; i < items.length; i++)
      if (answers[i] != items[i].key) i,
  ];
}

const mockPapers = {
  CambridgeLevelId.ket: [
    MockPaper('时间与地点 · 圈出通知中的日期，听到 but 后留意计划变化。available 表示有空，entrance 是入口。', [
      MockItem(
        'Pool closed on Monday. Lessons start again on Tuesday.\nWhen can you next have a lesson after Sunday?',
        ['Sunday', 'Monday', 'Tuesday'],
        2,
        'closed 表示停开，start again 才是恢复上课。',
      ),
      MockItem(
        'I am only ___ after six. Can we meet at seven?',
        ['available', 'heavy', 'lost'],
        0,
        'available 表示有空，after six 限定时间。',
      ),
      MockItem(
        'Wait at the main ___, just outside the doors.',
        ['ceiling', 'entrance', 'island'],
        1,
        'doors 提示在入口处。',
      ),
      MockItem(
        'When will they meet?',
        ['5:00', '5:15', '5:30'],
        1,
        '五点再加十五分钟。',
        'Let’s meet at five. Oh, my class finishes at five. Give me fifteen minutes to walk there.',
      ),
      MockItem(
        'What must Ben bring?',
        ['A bottle of water', 'A bicycle', 'A sandwich'],
        0,
        '食物和车已备好，只缺饮用水。',
        'Ben, Dad has packed our lunch and we can use the bikes at the park. Just bring some water.',
      ),
    ]),
    MockPaper('出行与叙事 · 先排事件顺序，再用 because 补原因。during 后面接名词，afterwards 单独表示后来。', [
      MockItem(
        'Please do not take photos during the film.\nWhat is the rule?',
        [
          'Leave your phone at home',
          'No pictures while watching',
          'Buy tickets online',
        ],
        1,
        'during the film 只限制放映期间。',
      ),
      MockItem(
        'We saw the exhibition. ___, we went for lunch.',
        ['During', 'Among', 'Afterwards'],
        2,
        '后面是完整句子，用 Afterwards 表示接下来的事。',
      ),
      MockItem(
        'Mia missed her bus ___ she got up late.',
        ['because', 'but', 'or'],
        0,
        '起晚了是原因。',
      ),
      MockItem(
        'Where is the bag now?',
        ['On the bus', 'At school', 'At the station'],
        2,
        'now 问现在的位置。',
        'I left my bag on the bus to school. The driver found it and took it to the station. I’ll collect it there tonight.',
      ),
      MockItem(
        'What did the girl buy?',
        ['A ticket', 'A drink', 'A book'],
        1,
        '票由朋友送，书没有买。',
        'My friend gave me a ticket for the exhibition. The books there were expensive, so I just bought some juice.',
      ),
    ]),
  ],
  CambridgeLevelId.pet: [
    MockPaper('计划与安排 · 区分原计划和最终决定。fortnight 是两周，fare 是车费。写邮件时逐条回应对方。', [
      MockItem(
        'Jo needs a quiet place to study after 6 pm without spending money. Which suits her?',
        [
          'Free library until 5',
          'Free study room until 8 pm',
          'Quiet café until 9 pm, drink required',
        ],
        1,
        '逐一核对时间、费用和环境。',
      ),
      MockItem(
        'The course lasts a fortnight, so you will finish in ___.',
        ['two days', 'four weeks', 'two weeks'],
        2,
        'a fortnight 等于 fourteen days。',
      ),
      MockItem(
        'Does the bus ___ include the return journey?',
        ['fare', 'salary', 'rent'],
        0,
        'fare 指乘坐公共交通的费用。',
      ),
      MockItem(
        'Why did the group change destination?',
        ['Cost', 'Weather', 'Crowds'],
        1,
        '费用可接受，风才是改行程的原因。',
        'The coach to the coast was cheaper than expected. But with strong winds forecast, we voted for the museum, despite the crowds.',
      ),
      MockItem(
        'What should visitors do before arrival?',
        ['Print a ticket', 'Buy lunch', 'Choose a workshop'],
        2,
        'online today 要求提前选课。',
        'Your phone ticket is fine and lunch is provided. Please select your workshop online today as places cannot be changed at reception.',
      ),
    ]),
    MockPaper('人物与感受 · 从行为推断态度，留意 although 和 instead。grateful 表示感激，ambition 指志向。', [
      MockItem(
        'I almost gave up blogging until a reader said my post had helped her. Now I publish weekly.\nWhat changed the writer’s mind?',
        ['A reader’s message', 'A new job', 'A weekly deadline'],
        0,
        'until 后给出转折的触发因素。',
      ),
      MockItem(
        'I am grateful ___ my coach for her advice.',
        ['at', 'to', 'on'],
        1,
        'be grateful to 人 for 事。',
      ),
      MockItem(
        'His lifelong ___ was to direct a film.',
        ['arrival', 'depth', 'ambition'],
        2,
        'lifelong ambition 是毕生志向。',
      ),
      MockItem(
        'How did the speaker feel after the race?',
        ['Guilty', 'Proud', 'Disappointed'],
        1,
        '虽然没赢，却打破个人纪录。',
        'I thought I’d be disappointed if I didn’t win. In fact I came fifth, but beating my own record made me feel great.',
      ),
      MockItem(
        'What will the friends do first?',
        ['Collect boxes', 'Make posters', 'Call the school'],
        0,
        '学校已联系，海报要等拿到纸箱。',
        'I’ve already called the school. We need cardboard for the posters, so let’s pick up some boxes from the shop on our way.',
      ),
    ]),
  ],
  CambridgeLevelId.fce: [
    MockPaper('论证与搭配 · 区分作者让步和结论。be accustomed to 中的 to 是介词。写议论文时用具体例子支持观点。', [
      MockItem(
        'Although the trial improved attendance, its effect on performance remains unclear.\nWhat does the writer imply?',
        [
          'The trial failed',
          'Better results cannot yet be claimed',
          'Attendance figures are unreliable',
        ],
        1,
        '让步从句肯定出勤改善，主句保留对成绩的判断。',
      ),
      MockItem(
        'Students accustomed to ___ independently may find teamwork demanding.',
        ['work', 'worked', 'working'],
        2,
        '介词 to 后接动名词。',
      ),
      MockItem(
        'The interviewee ___ a lasting impression on the panel.',
        ['made', 'did', 'set', 'held'],
        0,
        'make an impression on 是固定搭配。',
      ),
      MockItem(
        'What reservation does the speaker express?',
        ['Cost', 'Long-term relevance', 'Staff availability'],
        1,
        '担心的是将来技能是否仍然有用。',
        'The training is affordable and our tutors are excellent. What bothers me is whether the skills we acquire will still be in demand a decade from now.',
      ),
      MockItem(
        'What surprised the student?',
        ['The workload', 'The equipment', 'The value of criticism'],
        2,
        '原先害怕反馈，后来发现反馈最有帮助。',
        'I expected long hours and basic equipment. What I hadn’t bargained for was how much I’d learn from the feedback sessions I’d been dreading.',
      ),
    ]),
    MockPaper('评价与推断 · 识别委婉批评，留意否定和比较。noticeable 修饰名词，noticeably 修饰形容词。', [
      MockItem(
        'For all its elegant design, the gallery does little to help newcomers find their way.\nThe reviewer criticises its…',
        ['navigation', 'appearance', 'admission policy'],
        0,
        'For all 表示尽管，批评的是导向。',
      ),
      MockItem(
        'The change was barely ___. (NOTICE)',
        ['noticeably', 'noticeable', 'noticing', 'notice'],
        1,
        '系动词后用形容词，barely 表示几乎不。',
      ),
      MockItem(
        'The conference was postponed ___ to a transport strike.',
        ['because', 'despite', 'owing', 'since'],
        2,
        'owing to 后接名词，because 需搭配 of。',
      ),
      MockItem(
        'Why does the speaker recommend the town?',
        ['Its nightlife', 'Its crafts', 'Its prices'],
        1,
        '真正吸引人的是手艺人现场制作。',
        'It’s hardly a bargain and there’s little to do after dark. Still, watching local artisans turn clay into intricate bowls is worth the trip alone.',
      ),
      MockItem(
        'What do the speakers agree on?',
        [
          'More consultation is needed',
          'The budget is too small',
          'The site is ideal',
        ],
        0,
        '两人对地点有分歧，都希望听居民意见。',
        'I love the site, but shouldn’t residents have a say? Absolutely. I’m less convinced about the location myself. Let’s hear from the community before committing.',
      ),
    ]),
  ],
};
