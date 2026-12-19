import 'cambridge_catalog.dart';

/// Locally authored practice only. IDs and text stay fixed for saved attempts.
class ReadItem {
  const ReadItem(
    this.skill,
    this.text,
    this.ask,
    this.options,
    this.answer,
    this.why,
  );
  final int skill;
  final String text;
  final String ask;
  final List<String> options;
  final int answer;
  final String why;
  String get material => text.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');
}

const List<String> petSkills = <String>['时间与例外', '价格与资格', '地点与目的'];
const List<ReadItem> diagnostic = <ReadItem>[
  ReadItem(
    0,
    'The pool opens at seven on weekdays except Friday, when staff training takes the first two hours.',
    'When can Sam swim on Friday morning?',
    <String>['At seven', 'At eight', 'At nine'],
    2,
    'Friday 是例外，七点起的两小时用于培训。',
  ),
  ReadItem(
    1,
    'Tickets cost £7 each. One adult goes free with every two paying children.',
    'What does a parent pay in total for herself and two children?',
    <String>['£7', '£14', '£21'],
    1,
    '两个孩子各付 £7，陪同家长免费。',
  ),
  ReadItem(
    2,
    'Bring your sketchbook to the station. We will walk to the castle to draw its towers, then meet our coach by the river.',
    'Where will the group draw?',
    <String>['At the castle', 'At the station', 'By the river'],
    0,
    '车站是集合点，城堡是写生地点。',
  ),
  ReadItem(
    0,
    'The planetarium tour takes 45 minutes. Doors close ten minutes before the 3 pm show.',
    'Which arrival is early enough?',
    <String>['2:55', '2:45', '3:00'],
    1,
    '14:50 关门，14:45 来得及。',
  ),
  ReadItem(
    1,
    'The junior lab is open to anyone aged 11–14. Members can bring one friend of the same age group.',
    'Which friend can a 12-year-old member invite?',
    <String>['A 15-year-old', 'A 10-year-old', 'A 14-year-old'],
    2,
    '同伴也要在 11 到 14 岁之间。',
  ),
  ReadItem(
    2,
    'I can lend you a guitar, but our evening group only performs songs we already know. The morning group teaches new players.',
    'Which group suits someone who has never played?',
    <String>['The morning group', 'The evening group', 'Both groups'],
    0,
    'new players 对应初学者，借到乐器不代表课程适合。',
  ),
];

class PetMini {
  const PetMini(
    this.title,
    this.tip,
    this.model,
    this.changed,
    this.changedAnswer,
    this.fresh,
    this.next,
    this.week,
  );
  final String title;
  final String tip;
  final String changed;
  final int changedAnswer;
  final ReadItem model;
  final ReadItem fresh;
  final ReadItem next;
  final ReadItem week;
  int get skill => model.skill;
}

const List<PetMini> petMinis = <PetMini>[
  PetMini(
    '选对活动日',
    '先圈能去的日期，再看时段。周末两天不能互换。',
    ReadItem(
      0,
      'Mia is free on Saturday morning. She wants free outdoor photography.',
      'Choose a walk for Mia.',
      <String>[
        'Park · Saturday 10 am, outdoors, no charge',
        'Studio · Saturday 10 am, indoors, free',
        'River · Sunday 10 am, outdoors, free',
      ],
      0,
      'no charge 与 free 同义。Park 同时符合时间、地点和价格；Studio 在室内，River 在周日。',
    ),
    'Mia can now go only on Sunday morning.',
    2,
    ReadItem(
      0,
      'Toby works on Saturdays. He wants a Sunday sport before lunch with no booking.',
      'Where should Toby go?',
      <String>[
        'Tennis · Saturday 10, walk in',
        'Running · Sunday 9, just turn up',
        'Cycling · Sunday 10, reserve a place',
      ],
      1,
      'just turn up 表示无需预约。另两项分别与周日和免预约冲突。',
    ),
    ReadItem(
      0,
      'May is busy until noon on Wednesday and works all day Thursday. She needs a weekday cooking class this week.',
      'Which class fits?',
      <String>['Wednesday 10 am', 'Thursday 3 pm', 'Wednesday 2 pm'],
      2,
      'until noon 表示周三中午之后才有空。',
    ),
    ReadItem(
      0,
      'The library needs helpers on alternate Saturdays, starting on 3 May. Kim is available on 10, 17 and 24 May.',
      'When can Kim help?',
      <String>['17 May', '10 May', '24 May'],
      0,
      'alternate 表示隔周一次，3 日之后是 17 日。',
    ),
  ),

  PetMini(
    '留出入场时间',
    '从最晚入场时间向前推，核对行程有没有余量。',
    ReadItem(
      0,
      'Nina leaves at 2 pm. Her bus takes 20 minutes. Guests need to arrive 15 minutes before the film.',
      'What is the earliest film she can see?',
      <String>['2:15', '2:30', '2:45'],
      2,
      '14:20 到达，最早能看 14:35 以后的场次。',
    ),
    'The bus now takes ten minutes.',
    1,
    ReadItem(
      0,
      'Ben can reach the pier at 10:40. Boat passengers must check in at least half an hour before departure.',
      'Which is the first boat Ben can take?',
      <String>['11:10', '11:00', '11:45'],
      0,
      '10:40 加三十分钟刚好 11:10，at least 含临界值。',
    ),
    ReadItem(
      0,
      'A workshop begins at noon. Walkers take 25 minutes to get there and need ten minutes to collect equipment first.',
      'What is the latest time to set off?',
      <String>['11:35', '11:25', '11:50'],
      1,
      '两段准备时间相加，再从正午减去 35 分钟。',
    ),
    ReadItem(
      0,
      'Lou finishes work at 5:20. It takes a quarter of an hour to cycle to the theatre. The doors shut five minutes before each play.',
      'What is the earliest possible start?',
      <String>['5:25', '5:35', '5:40'],
      2,
      '5:35 抵达，再留五分钟入场。',
    ),
  ),
  PetMini(
    '算清活动总价',
    '先算每个人的费用，再加必须付的材料费。',
    ReadItem(
      1,
      'Jack has £10 and no equipment. He would like to try painting.',
      'Which activity is within budget?',
      <String>[
        'Oils · £9 plus £3 for brushes',
        'Watercolours · £10, everything included',
        'Drawing · £5, bring your own kit',
      ],
      1,
      '水彩已经包含了所有材料，油画共需 £12，素描还得自备工具。',
    ),
    'Jack now has £12 and specifically wants to try oils.',
    0,
    ReadItem(
      1,
      'Ava and Jo have £18 between them and need to hire a racket each.',
      'Which court can they afford?',
      <String>[
        'Hill · £16 per court, £2 per racket',
        'Bay · £10 each, free hire',
        'Lake · £14 per court, £2 per racket',
      ],
      2,
      'Lake 的场地费只收一次，两支球拍加起来 £4。',
    ),
    ReadItem(
      1,
      'Admission to the fair is £4. Ride tickets are £2 each or three for £5.',
      'What is the lowest cost of entry and three rides?',
      <String>['£9', '£10', '£5'],
      0,
      '门票加三次套票是 £4 加 £5。',
    ),
    ReadItem(
      1,
      'Kayaking costs £6 an hour per person. Each pair must hire a boat for a flat fee of £4.',
      'What do two friends pay for two hours together?',
      <String>['£20', '£28', '£32'],
      1,
      '两人两小时共 £24，一次性船费 £4。',
    ),
  ),
  PetMini(
    '核对报名资格',
    '先找年龄边界，再看是否要求陪同、会员或经验。',
    ReadItem(
      1,
      'At 13, Lee is a beginner and wants to take a dance class alone.',
      'Which group can he join?',
      <String>[
        'Steps · beginners under 13',
        'Pulse · experienced dancers aged 13+',
        'Move · beginners aged 12 and over',
      ],
      2,
      'under 13 不含 13 岁。Pulse 要求有经验。',
    ),
    'Lee is now an experienced dancer looking for an advanced class.',
    1,
    ReadItem(
      1,
      'Zoe is 14 and is not a member. Her father can stay for the whole trip.',
      'Which walk can she join?',
      <String>[
        'Forest · under-16s with an adult, visitors welcome',
        'Cliff · members only',
        'Hill · minimum age 15',
      ],
      0,
      'visitors welcome 和 with an adult 两项都满足。',
    ),
    ReadItem(
      1,
      'The chess final is for club members who have won at least one game this term.',
      'Who qualifies?',
      <String>[
        'A visitor with two wins',
        'A member with one win this term',
        'A member who won last term only',
      ],
      1,
      '会员身份和本学期胜局缺一不可。',
    ),
    ReadItem(
      1,
      'Anyone of 15 or over can help at the festival. Younger volunteers must come with an adult and have written permission.',
      'Who can help?',
      <String>[
        'An unaccompanied 14-year-old with a letter',
        'A 13-year-old with a parent but no letter',
        'A 15-year-old on her own',
      ],
      2,
      'of 15 or over 含 15 岁，两个附加条件只适用于更小的志愿者。',
    ),
  ),
  PetMini(
    '分清集合点和目的地',
    '把活动按顺序排好，题目问哪一步就找哪一步。',
    ReadItem(
      2,
      'Meet outside the museum to collect bikes. We will cycle to the farm for lunch and finish at the lake.',
      'Where will we eat?',
      <String>['At the farm', 'At the lake', 'At the museum'],
      0,
      'for lunch 紧跟 farm，集合和终点都不能代替午餐地。',
    ),
    'Lunch has been moved to the finish of the ride.',
    1,
    ReadItem(
      2,
      'Pick up your map at the café and follow the path to the fort. A guide will show us around before we return our maps at the hotel.',
      'Where does the guided visit take place?',
      <String>['At the café', 'At the fort', 'At the hotel'],
      1,
      'show us around 指到达要塞之后的参观。',
    ),
    ReadItem(
      2,
      'Our concert is in the garden behind the library. Anyone who needs a ticket should call at the town hall before going there.',
      'Where are tickets available?',
      <String>['The library', 'The garden', 'The town hall'],
      2,
      'call at 是到访，town hall 是取票点。',
    ),
    ReadItem(
      2,
      'We used to start our hike at the bridge. From this month we gather at the mill instead and take the same route to the waterfall.',
      'Where should new walkers wait?',
      <String>['At the mill', 'At the bridge', 'At the waterfall'],
      0,
      'instead 表明新集合地点取代了原先的桥。',
    ),
  ),
  PetMini(
    '辨别活动真正目的',
    '找活动能让你做什么，排除只提到同一个关键词的选项。',
    ReadItem(
      2,
      'Eva would like to learn to repair old toys herself rather than buy new ones.',
      'Which event suits Eva?',
      <String>[
        'Market · buy restored toys',
        'Fix It · practise with a mechanic',
        'Gallery · view historic toys',
      ],
      1,
      'practise 和 herself 对应，需要亲自动手。',
    ),
    'Eva wants to see how toys looked a century ago without buying anything.',
    2,
    ReadItem(
      2,
      'Omar knows how to sail. He wants to meet other sailors for weekend trips, without taking lessons.',
      'Which is his best choice?',
      <String>[
        'School · weekend courses for all levels',
        'Harbour · watch a race on Sunday',
        'Club · join our Saturday crews for free',
      ],
      2,
      'join our crews 可以上船结伴航行，观看比赛无法满足需求。',
    ),
    ReadItem(
      2,
      'Sally wants advice about publishing her own poems. She is not keen on reading them aloud.',
      'Which session fits?',
      <String>[
        'Editors explain how to get into print',
        'Perform your poems on stage',
        'Listen to famous poets',
      ],
      0,
      'get into print 就是发表，听朗诵和自己上台均不匹配。',
    ),
    ReadItem(
      2,
      'Hugo is happy with his camera but would like comments on photos he has already taken.',
      'What should he choose?',
      <String>[
        'Try our latest cameras',
        'Bring six pictures for a group review',
        'Join a sunrise photo walk',
      ],
      1,
      'group review 是对已有照片的评价。',
    ),
  ),
];

/// Each form is reserved for one personal sitting. Replays use the review
/// screen and never create a new result. Practice and follow-ups stay separate.
class ReadingPack {
  const ReadingPack(
    this.minutes,
    this.skills,
    this.trial,
    this.forms,
    this.boost,
  );
  final int minutes;
  final List<String> skills;
  final ReadItem trial;
  final List<List<ReadItem>> forms;
  final List<ReadItem> boost;
}

const Map<CambridgeLevelId, ReadingPack>
readingPacks = <CambridgeLevelId, ReadingPack>{
  CambridgeLevelId.ket: ReadingPack(
    5,
    <String>['通知变化', '行动要求', '信息定位'],
    ReadItem(
      0,
      'The café closes at two today, one hour earlier than usual.',
      'When does it normally close?',
      <String>['At one', 'At two', 'At three'],
      2,
      '今天早关一小时，通常三点关。',
    ),
    <List<ReadItem>>[
      <ReadItem>[
        ReadItem(
          0,
          'Bus 8 will stop by the bank instead of the park on Monday only.',
          'Where can you catch Bus 8 on Monday?',
          <String>['By the park', 'By the bank', 'At the school'],
          1,
          'instead of 后面是被替换的地点。',
        ),
        ReadItem(
          1,
          'Art club: Put your name on the list by Friday. Bring paint on Tuesday.',
          'What must you do this week before the class?',
          <String>['Sign up', 'Buy a book', 'Wash the brushes'],
          0,
          'put your name on the list 表示报名。',
        ),
        ReadItem(
          2,
          'I left your bike in our garden. The key is in the box next to the front door. Love, Dad',
          'What is in the box?',
          <String>['A bike', 'A letter', 'A key'],
          2,
          '第二句说明了钥匙在哪。',
        ),
        ReadItem(
          0,
          'No hot meals until our new kitchen opens. Cold drinks and sandwiches still available.',
          'What can customers buy now?',
          <String>['Soup', 'Sandwiches', 'Hot rice'],
          1,
          'still available 表示仍然供应。',
        ),
      ],
      <ReadItem>[
        ReadItem(
          1,
          'Computer room: Save your work and turn off the screen before leaving. Do not turn off the computer.',
          'What should you switch off?',
          <String>['The screen', 'The computer', 'The lights'],
          0,
          '注意区分 screen 和 computer。',
        ),
        ReadItem(
          2,
          'I can lend you my tent. My brother needs the sleeping bag, so ask Sue for one. – Ali',
          'What does Ali offer?',
          <String>['A bag', 'A blanket', 'A tent'],
          2,
          '第一句明确说能借帐篷。',
        ),
        ReadItem(
          0,
          'The 6 pm football match is now at half past six. The field is the same.',
          'What has changed?',
          <String>['The team', 'The time', 'The place'],
          1,
          '时间晚了半小时，场地不变。',
        ),
        ReadItem(
          1,
          'Please show this message at the desk to collect your free photo.',
          'How do you get the photo?',
          <String>['Show the message', 'Send money', 'Make a phone call'],
          0,
          'show 是出示，free 表示免费。',
        ),
      ],
    ],
    <ReadItem>[
      ReadItem(
        0,
        'The bookshop is open as usual but the reading corner is closed this week.',
        'What can people still do there?',
        <String>['Sit in the reading corner', 'Buy books', 'Borrow games'],
        1,
        '书店照常营业，只有阅读角关闭。',
      ),
      ReadItem(
        1,
        'School picnic: Take water. We will give everyone lunch and a hat.',
        'What do you need to bring?',
        <String>['A hat', 'Lunch', 'Water'],
        2,
        'Take 表示需要自己带。',
      ),
      ReadItem(
        2,
        'Tom, your coat is on the bed. I put your gloves in the car and your shoes by the door.',
        'Where are the gloves?',
        <String>['In the car', 'On the bed', 'By the door'],
        0,
        '要找 gloves 对应的地点。',
      ),
    ],
  ),
  CambridgeLevelId.pet: ReadingPack(
    7,
    petSkills,
    ReadItem(
      2,
      'Fay hopes to get better at telling stories to listeners. She is already a confident writer.',
      'Which workshop should she choose?',
      <String>[
        'Speaking to an audience',
        'Writing a first draft',
        'Designing covers',
      ],
      0,
      'listeners 对应 audience，重点是口头讲述。',
    ),
    <List<ReadItem>>[
      <ReadItem>[
        ReadItem(
          0,
          'The science museum runs hourly tours from 10 am, except at noon when the guides take a break. Visitors must arrive ten minutes early.',
          'Pat reaches the desk at 11:05. Which is the next available tour?',
          <String>['11 am', 'Noon', '1 pm'],
          2,
          '11 点已过，中午停开，下一场是下午一点。',
        ),
        ReadItem(
          1,
          'All tickets cost £8, with a quarter off for students showing a college card. No discounts apply on Sundays.',
          'How much will two students with cards pay on Saturday?',
          <String>['£12', '£14', '£16'],
          0,
          '周六打七五折，每张 £6。',
        ),
        ReadItem(
          2,
          'Volunteers are needed to label photos taken during the last century. You will use a computer in the town archive, not a camera.',
          'Who would enjoy this most?',
          <String>[
            'An outdoor photographer',
            'A local history fan who likes organising files',
            'A student learning to use a camera',
          ],
          1,
          '核心任务是整理老照片。',
        ),
        ReadItem(
          1,
          'Anyone can watch the skateboard display, but only competitors who have previously won a local event may enter the final.',
          'Who can take part in the final?',
          <String>[
            'A first-time rider',
            'A regular spectator',
            'A local race winner',
          ],
          2,
          '区分 watch 和 enter，参赛有获胜要求。',
        ),
      ],
      <ReadItem>[
        ReadItem(
          2,
          'Although the play is sold out, the theatre is looking for people to help paint the scenery. No previous experience is needed.',
          'Who should contact the theatre?',
          <String>[
            'A visitor wanting a ticket',
            'A beginner interested in making stage sets',
            'An actor seeking a role',
          ],
          1,
          'paint the scenery 指制作舞台布景。',
        ),
        ReadItem(
          0,
          'The last ferry usually sails at six. During the festival there is one extra crossing, forty minutes later, except on the final evening.',
          'When is the last ferry on the final evening?',
          <String>['6:00', '6:40', '5:20'],
          0,
          '最后一晚不加班，按常规时间开。',
        ),
        ReadItem(
          1,
          'A family pass covers two adults and up to three children. Anyone aged sixteen or more counts as an adult.',
          'Which group can use one pass?',
          <String>[
            'Three parents and a baby',
            'Two parents and their 16-year-old',
            'One parent with children aged 9, 13 and 17',
          ],
          2,
          '17 岁按成人计算，加一位家长恰好两位成人。',
        ),
        ReadItem(
          2,
          'Sign in at the gym. Coaches will then lead you across the road to practise on the school field. Showers are available afterwards at the pool.',
          'Where is the training held?',
          <String>['At the gym', 'On the field', 'At the pool'],
          1,
          'practise 对应训练地点。',
        ),
      ],
    ],
    <ReadItem>[
      ReadItem(
        0,
        'During term the book bus comes every Tuesday. In the holidays it visits only on the first Tuesday of the month.',
        'The entire month is a holiday. Which visit is certain?',
        <String>['The first Tuesday', 'Every Tuesday', 'The last Tuesday'],
        0,
        '假期规则优先于平常规则。',
      ),
      ReadItem(
        1,
        'Two friends want to rent skates. The ice rink charges £5 each to enter and £3 per pair of skates.',
        'What will they pay altogether?',
        <String>['£13', '£16', '£10'],
        1,
        '每人门票加租鞋 £8。',
      ),
      ReadItem(
        2,
        'Rita wants to sell jewellery she makes, without learning any new techniques.',
        'Which event is suitable?',
        <String>[
          'Design lessons',
          'A guided factory tour',
          'A market offering stalls to makers',
        ],
        2,
        'stalls 是供制作者售卖作品的摊位。',
      ),
    ],
  ),

  CambridgeLevelId.fce: ReadingPack(
    9,
    <String>['态度推断', '细节与限制', '篇章衔接'],
    ReadItem(
      0,
      'The new layout is hardly a disaster, though I would hesitate to call it an improvement.',
      'How does the writer feel about the change?',
      <String>['Delighted', 'Unconvinced', 'Deeply offended', 'Relieved'],
      1,
      '两处保留语气说明作者并不确信有进步。',
    ),
    <List<ReadItem>>[
      <ReadItem>[
        ReadItem(
          0,
          'When the council announced its rooftop gardens, I pictured another expensive publicity stunt. Yet the quiet queue of neighbours waiting to tend the tomatoes each morning has made me reconsider.',
          'What does the writer imply?',
          <String>[
            'The gardens are too costly to maintain.',
            'The council should advertise more.',
            'Local involvement challenged a negative assumption.',
            'Residents resent having to wait.',
          ],
          2,
          'Yet 和 reconsider 表明居民参与让作者改变了最初判断。',
        ),
        ReadItem(
          1,
          'Applicants may submit two unpublished stories, provided neither is under consideration elsewhere. Work appearing on a personal blog is deemed published for this purpose.',
          'Which submission is eligible?',
          <String>[
            'One new story sent only to this competition',
            'Two stories entered in another open contest',
            'One piece from a private blog archive already posted online',
            'Three previously unseen stories',
          ],
          0,
          '至多两篇，不能发表过或同时在投。',
        ),
        ReadItem(
          2,
          'Repairing the old clock took barely a week. Persuading the owners to let us try, on the other hand, took months. That delay nearly cost us our grant.',
          'What does “That delay” refer to?',
          <String>[
            'Waiting for spare parts',
            'Receiving the grant',
            'Fixing the mechanism',
            'Getting permission',
          ],
          3,
          'That delay 回指取得同意花费数月。',
        ),
        ReadItem(
          0,
          'The novelist certainly knows her subject. If only she had felt less obliged to share every last detail with us.',
          'What criticism is being made?',
          <String>[
            'The setting lacks credibility.',
            'The research overwhelms the story.',
            'The subject is unfamiliar.',
            'The ending is too abrupt.',
          ],
          1,
          'If only 暗示作者希望删减过多的细节。',
        ),
      ],
      <ReadItem>[
        ReadItem(
          1,
          'Passes bought on board are valid until midnight. Those purchased online, by contrast, expire exactly 24 hours after activation, which occurs when the first journey begins.',
          'When does an online pass first used at 4 pm on Friday expire?',
          <String>[
            'At midnight on Friday',
            'At the end of Saturday',
            'At 4 pm on Saturday',
            'A day after purchase',
          ],
          2,
          '网上票从第一次使用算起，整整 24 小时。',
        ),
        ReadItem(
          2,
          'We expected the archive to attract historians. What we had failed to anticipate was its popularity among designers. It was this that prompted the decision to digitise the fabric samples.',
          'What led to the decision?',
          <String>[
            'Unexpected interest from designers',
            'The cost of storing samples',
            'Advice from historians',
            'A lack of visitors',
          ],
          0,
          'this 回指第二句的意外发现。',
        ),
        ReadItem(
          0,
          'At first sight, the exhibition seems oddly sparse. Give each object a moment, however, and the absence of clutter starts to feel like an invitation to look more closely.',
          'What is the writer suggesting?',
          <String>[
            'More exhibits would clarify the theme.',
            'The space is wasted.',
            'Visitors should leave quickly.',
            'The arrangement rewards patience.',
          ],
          3,
          'however 后面的评价说明留白让人愿意细看。',
        ),
        ReadItem(
          2,
          'The earlier prototype consumed less electricity. The latest version is quieter, though, and for residents living beside the machinery this outweighs the slight rise in running costs.',
          'What matters most to residents?',
          <String>[
            'Lower energy bills',
            'Reduced noise',
            'Faster production',
            'A smaller machine',
          ],
          1,
          'this 指向 quieter，outweighs 表示更受重视。',
        ),
      ],
    ],
    <ReadItem>[
      ReadItem(
        0,
        'A less ambitious director might have played it safe. I for one was grateful that she did not, occasional awkwardness notwithstanding.',
        'Which view is expressed?',
        <String>[
          'The risks were worthwhile.',
          'The production was too cautious.',
          'Nothing went wrong.',
          'The director lacked ambition.',
        ],
        0,
        'grateful 表明肯定，notwithstanding 引出让步。',
      ),
      ReadItem(
        1,
        'Members can cancel free of charge up to 48 hours before departure, unless the booking was made at a promotional rate, in which case no refund is due.',
        'Who qualifies for a full refund?',
        <String>[
          'A discounted customer a week ahead',
          'A regular member one day ahead',
          'A standard-rate member three days ahead',
          'A promotional customer two days ahead',
        ],
        2,
        '同时满足普通费率及提前至少两天。',
      ),
      ReadItem(
        2,
        'Two remedies were proposed: replacing the entire roof or reinforcing its beams. The latter could be undertaken without closing the hall.',
        'What would allow the hall to stay open?',
        <String>[
          'Removing the roof',
          'Strengthening the beams',
          'Delaying both projects',
          'Finding a new hall',
        ],
        1,
        'the latter 指两个方案中的后者。',
      ),
    ],
  ),
};
