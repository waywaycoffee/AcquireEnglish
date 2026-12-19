import 'cambridge_catalog.dart';
import 'reading_content.dart';
import 'reading_store.dart';

/// Original two-turn dialogues. Offsets refer to the exact, verified MP3
/// whose digest is also the OSS filename. No preview of the transcript in a sitting.
class Dialogue extends ReadItem {
  const Dialogue(
    this.sha,
    this.cueMs,
    this.durationMs,
    int skill,
    String text,
    String question,
    List<String> choices,
    int correct,
    String feedback,
  ) : super(skill, text, question, choices, correct, feedback);
  final String sha;
  final int cueMs;
  final int durationMs;
  String get evidence => text.split('\n').last;
  ReadItem get blind =>
      ReadItem(skill, '听对话，选出最合适的答案。', ask, options, answer, why);
}

abstract interface class ListeningAudio {
  Future<void> prepare(Dialogue source);
  Future<void> play(Dialogue source, {bool cue = false});
  Future<void> stop();
  void dispose();
}

typedef ListeningAudioFactory = ListeningAudio Function();

/// Reuse the timed paper ledger with its own namespace. A successful
/// sound check and full local preflight are required for a fresh sitting.
class ListeningStore extends ReadingStore {
  ListeningStore(ReadingStore reading)
    : super(
        reading.prefs,
        '${reading.key}.listening',
        reading.level,
        clock: reading.clock,
      );
  List<Dialogue> get clips => dialogues[level]!;
  @override
  ReadingPack get pack => ReadingPack(
    <int>[4, 5, 6][level.index],
    const <List<String>>[
      <String>['时间与改期', '适用对象', '地点与行动'],
      <String>['最终决定', '动机与原因', '任务分工'],
      <String>['态度与保留', '隐含因果', '条件与例外'],
    ][level.index],
    clips.first,
    <List<ReadItem>>[clips.sublist(1, 4), clips.sublist(4, 7)],
    clips.sublist(7, 9),
  );
  bool checked = false;
  bool _opening = false;
  Future<void> soundCheck(ListeningAudio audio) async {
    checked = false;
    await audio.play(clips.first);
    checked = true;
  }

  @override
  Future<ReadingSitting?> start() async {
    if (current != null) return settle(current!.month);
    throw StateError('请先完成试音和整卷检查');
  }

  Future<ReadingSitting?> begin(
    ListeningAudio audio,
    bool Function() stillHere, {
    Future<bool> Function()? confirm,
  }) async {
    if (_opening || !checked || !stillHere()) return null;
    if (current != null) return start();
    final int? form = freshForm;
    if (form == null) return null;
    final String expected = month;
    _opening = true;
    try {
      for (final ReadItem item in pack.forms[form]) {
        await audio.prepare(item as Dialogue);
        if (!stillHere()) return null;
      }
      if (confirm != null && !await confirm()) return null;
      if (month != expected || form != freshForm || !checked || !stillHere()) {
        return null;
      }
      return await super.start();
    } finally {
      _opening = false;
    }
  }

  Dialogue follow(ReadingSitting r) => clips[7 + r.form];
  int followDate(ReadingSitting r) {
    final DateTime date = DateTime.fromMillisecondsSinceEpoch(r.submitted!);
    return DateTime.utc(
      date.year,
      date.month,
      date.day + 1,
    ).difference(DateTime.utc(1970)).inDays;
  }

  bool followDue(ReadingSitting r) =>
      r.done && first('follow.${r.month}') == null && today >= followDate(r);
  bool heard(ReadingSitting r, int i) => note('heard.${r.month}.$i') == 'yes';
  Future<void> markHeard(ReadingSitting r, int i) =>
      saveNote('heard.${r.month}.$i', 'yes');
  @override
  Future<ReadingSitting> settle(
    String id, {
    bool submit = false,
    int? index,
    int? choice,
    bool unsure = false,
  }) {
    if (index != null &&
        choice != null &&
        choice >= 0 &&
        !heard(read(id)!, index)) {
      return super.settle(id);
    }
    return super.settle(
      id,
      submit: submit,
      index: index,
      choice: choice,
      unsure: unsure,
    );
  }
}

const Map<CambridgeLevelId, List<Dialogue>>
dialogues = <CambridgeLevelId, List<Dialogue>>{
  CambridgeLevelId.ket: <Dialogue>[
    Dialogue(
      '52c9e1439c215899e5c59a8a7cb958ef5ffbb2747955dc5a5b34687b83d79122',
      2279,
      7451,
      0,
      'Are we playing tennis at nine today?\nNo, it starts at ten. Please get here at a quarter to ten.',
      'When does the game start?',
      <String>['9:00', '9:45', '10:00'],
      2,
      '九点是原计划，九点四十五集合，十点才开始。',
    ),
    Dialogue(
      'c0ecee7038c3e033ee0c06dacc0355637849a41be368f3b3e7fe6fe10f2c0b78',
      3602,
      8419,
      0,
      'Is our music class still on Friday after school?\nThe teacher is away on Friday. Come on Thursday instead, at the same time.',
      'Which day is the music class?',
      <String>['Thursday', 'Friday', 'Saturday'],
      0,
      'instead 表示改用星期四，时段没有变。',
    ),
    Dialogue(
      '1ca87162700f86d9c8dddf7c2dc9f624fee906d69b3d897292d8cbd9cfd30c60',
      2314,
      7544,
      1,
      'Can everyone join the trip to the farm?\nOnly children in the art club can go. Parents can help at school.',
      'Who can go on the trip?',
      <String>['All pupils', 'Art club members', 'Parents'],
      1,
      'only 限定了参加者，家长在学校帮忙。',
    ),
    Dialogue(
      '05aa86b7b6cdaef58c0166bb2ea3d3a230d600d5e6a069cec99e89baed519cae',
      3369,
      7891,
      2,
      'Shall I wait outside the library or by the café?\nThe café is closed. Meet me at the bus stop across from the library.',
      'Where will they meet?',
      <String>['At the café', 'Outside the library', 'At the bus stop'],
      2,
      'across from 说明方位，集合点是车站。',
    ),
    Dialogue(
      'b693dae8b7ab57009c219a828d892d1ee8b1cc2f785d61bce606104c6efa5d3f',
      3788,
      9204,
      0,
      'The shop usually closes at six. Will I have time after work?\nToday it stays open until eight. The last bus home leaves at seven.',
      'When does the shop close today?',
      <String>['At six', 'At seven', 'At eight'],
      2,
      'until eight 是今天的关门时间，七点是班车时间。',
    ),
    Dialogue(
      'e09787ab7f89f133008bba12da6f431352f14ebc08becd14c6fcee93aad57e78',
      3405,
      7753,
      1,
      'Do all the students need to take lunch tomorrow?\nStudents on the walk do. The others can eat at school as usual.',
      'Who must bring food?',
      <String>['Students on the walk', 'All students', 'Only teachers'],
      0,
      'do 代替 bring lunch，只有徒步组需要带饭。',
    ),
    Dialogue(
      'aa436b90e94e329852d403925a6b4fdf7809e00c6e8e586bfed09efa7ea4267a',
      2023,
      6780,
      2,
      'Can I buy a ticket on the train?\nNo. The ticket office is shut, so use the machine by the door.',
      'Where should the passenger get a ticket?',
      <String>['On the train', 'At the machine', 'At the ticket office'],
      1,
      '售票处关闭，so 后面给出实际办法。',
    ),
    Dialogue(
      'eaa0cd6144ebfe0a518f327de9e3f7a8032eef4c42c9689707e389f777cb9d8c',
      3300,
      7706,
      0,
      'Does the swimming lesson start at two as usual?\nJust this week it starts at half past two. The pool opens at one.',
      'When does the lesson start this week?',
      <String>['1:00', '2:00', '2:30'],
      2,
      '本周是例外，区分开门与上课。',
    ),
    Dialogue(
      'eea758d0a0923ec4c466a6bcfb1f62600e014e50b2d7f356d7682c9dd3de7608',
      2372,
      7336,
      2,
      'Will the school play be in the garden again?\nIt might rain, so we are using the hall next to the sports centre.',
      'Where will the play be?',
      <String>['In the hall', 'In the garden', 'In the sports centre'],
      0,
      'next to 提供位置线索，演出在礼堂里。',
    ),
    Dialogue(
      'e6553d175161bb6f0d043c70c86230a414daf1aa5c00417688013c3fa7a2303a',
      5638,
      10941,
      0,
      'Our cycling club usually meets at nine on Saturday. Is that right for this week?\nNo, the park opens late this Saturday. Meet at eleven instead, by the main gate.',
      'When should cyclists meet this Saturday?',
      <String>['9:00', '10:00', '11:00'],
      2,
      'nine 是平常时间。听到 instead 后，用 eleven 更新本周安排。',
    ),
    Dialogue(
      '6fa57daf806045abfe2835c603472d48c6e8832795ef2780be90396b4d280340',
      2639,
      9099,
      0,
      'Is the climbing wall open at ten on Sunday?\nSorry, the wall needs cleaning. The first group starts at half past eleven, not ten.',
      'What time does the first group start?',
      <String>['10:00', '11:30', '12:00'],
      1,
      'not ten 否定旧安排，half past eleven 才是首场时间。',
    ),
    Dialogue(
      '8f5ab12f6bac34726db96a69b09d4795b3e4c9e60fc79458cb50c727d1be2a63',
      2906,
      8477,
      0,
      'Does the yellow bus leave school at four today?\nIt normally does. Today the driver will leave at a quarter past four, from the east gate.',
      'When does the yellow bus leave today?',
      <String>['4:15', '4:00', '4:45'],
      0,
      'normally 引出旧时间，a quarter past four 是今天的新时间。',
    ),
    Dialogue(
      '17c187bd1a2c6c52bb18d83cea6f35e7ce1e382114d7a54a99244c2db7d89c7d',
      2360,
      8264,
      0,
      'Are we still meeting at the cinema at six?\nThe film starts at six now, so meet at half past five to buy tickets.',
      'When should the friends meet?',
      <String>['6:00', '6:30', '5:30'],
      2,
      '电影六点开始，买票需要提前半小时见面。',
    ),
  ],
  CambridgeLevelId.pet: <Dialogue>[
    Dialogue(
      '52d22a4ea3586345155c041b421fe37b8444b6f9bca20521c6517ceec57c36c8',
      4557,
      11087,
      0,
      "We agreed to go for a picnic, but the forecast looks terrible. How about the museum?\nThat would be fine if it were open. Let's spend the afternoon at the indoor market instead.",
      'Where do they decide to go?',
      <String>['The market', 'The museum', 'The park'],
      0,
      '博物馆没开，最终决定去室内市场。',
    ),
    Dialogue(
      '44bebf1f8c9d99c84aafa79ac974d174008baf17f55fe920f0b70bcb7517fdd9',
      4369,
      9700,
      0,
      "I thought we were taking the early train. Shall I buy tickets now?\nI've checked the price. The coach costs half as much and arrives in time, so let's book that.",
      'How will they travel?',
      <String>['By car', 'By train', 'By coach'],
      2,
      '最终决定由价格和到达时间共同决定，that 指长途汽车。',
    ),
    Dialogue(
      '2ce37a97df29cd06369c53a53edf9f61096994e95a2eec22a705c7f951d1fdd5',
      4328,
      10662,
      1,
      "Did you give up the evening class because of the long journey, or was the work too difficult?\nNeither, actually. I've been asked to look after my little brother on those evenings.",
      'Why did the student leave the class?',
      <String>['Family duties', 'Travel time', 'Difficult work'],
      0,
      'Neither 否定前面两个猜测，真正原因是照顾弟弟。',
    ),
    Dialogue(
      '6de24f40f004d4fd0be673d25740a035e3b4a3f57ace3965e38a6b6eb75bef7a',
      5402,
      10865,
      2,
      'I could bring the camera and take photos for our school website, if that helps.\nLou has already offered to do that. Could you write a short report while I interview the players?',
      'What is the first speaker asked to do?',
      <String>['Interview players', 'Write a report', 'Take photos'],
      1,
      'Could you 引出分配给对方的任务，采访由第二个人负责。',
    ),
    Dialogue(
      '9dabd34e28d0360f454c1cd509dfbd06b303292b084282f0da00d798ebe7983b',
      4856,
      11247,
      0,
      "I was going to order pizza for the party. Then I remembered two guests can't eat cheese.\nLet's make sandwiches so everyone can choose a filling. I'll leave the pizza menu at home.",
      'What food have they settled on?',
      <String>['Sandwiches', 'Pizza', 'Salad'],
      0,
      '第一个提议被放弃，最后决定做三明治。',
    ),
    Dialogue(
      'c215568fac0897d45ba421ffb1a6423ca31c1f918e9a3b7e20ab25c228e6c1f2',
      5309,
      10322,
      1,
      "I heard the outdoor concert was cancelled because they hadn't sold enough tickets.\nIn fact it sold out. The wind damaged the stage, and they couldn't repair it in time.",
      'What caused the cancellation?',
      <String>['Poor sales', 'Late performers', 'Damage to the stage'],
      2,
      'in fact 纠正传言，售票情况很好，舞台损坏才是原因。',
    ),
    Dialogue(
      '5865df238d79d965f98402432c67f1d171dac7156f2b8d4b9a2ed82ee6741d76',
      4760,
      11476,
      2,
      "I've made a poster for the book sale and sent it to all the teachers. Is there anything else?\nThe head teacher will announce it tomorrow. Please check the prices on the donated books before then.",
      'What does the second speaker want done next?',
      <String>['Make an announcement', 'Check book prices', 'Send a poster'],
      1,
      '先区分已完成事项和他人安排，please 后才是本人的下一步。',
    ),
    Dialogue(
      'd4b79c2e7c16e74736d0d30648b4448c258e0e5793f1b8698032db22d76ec1e4',
      5391,
      10886,
      0,
      "I was sure we'd chosen the beach for our last day, unless you'd rather go shopping.\nWe did, but the coach won't get us there in time. Let's take a short walk around the old town.",
      'What is their new plan?',
      <String>['Go shopping', 'Explore the old town', 'Visit the beach'],
      1,
      'but 后排除原计划，购物只是建议。',
    ),
    Dialogue(
      '9dbc67a5ce986b08f5be8ebc7eac3397943f4559c758d9c9af808dd63bd1ffc5',
      3486,
      10679,
      1,
      'Did you move your piano lesson because the new teacher was cheaper?\nActually the price went up. I changed so that I could practise at a weekend instead of missing football.',
      'Why change the lesson?',
      <String>[
        'To save money',
        'To learn a new instrument',
        'To avoid a timetable clash',
      ],
      2,
      'so that 说明动机，新安排避开足球活动。',
    ),
  ],
  CambridgeLevelId.fce: <Dialogue>[
    Dialogue(
      'bc8c3e489e25ebbdf5c00a7963d22d4471a24cf43eeff1854196c8fe00b41c0b',
      4670,
      12385,
      0,
      "Surely the whole point of moving the ticket office online was to cut queues. It sounds ideal.\nOn paper, perhaps. Having spent half an hour trying to reset my password, I'm less inclined to celebrate.",
      "What is the second speaker's view?",
      <String>[
        'Unqualified support',
        'Doubt based on experience',
        'Indifference to the change',
      ],
      1,
      '先让步，再用亲身经历表达保留态度。',
    ),
    Dialogue(
      '281407265abfaa439ecbaa5fad15c591ee5b0b754cb38ba8c0e5e89209204e50',
      5238,
      11177,
      0,
      "The new tram has been hailed as a triumph. Would you say the praise is justified?\nIt's certainly taken the pressure off the buses. Whether the savings in journey time warrant the expense is another matter.",
      'What reservation does the speaker have?',
      <String>[
        'The investment may be hard to justify.',
        'The buses have become overcrowded.',
        'The tram is rarely used.',
      ],
      0,
      'another matter 转向保留意见，聚焦成本与节省时间是否相称。',
    ),
    Dialogue(
      'f219183be6b8e145f1f1e50a3f55e98e0cb96c19d27043343a0458ff890203f9',
      5589,
      13228,
      1,
      "Given how much research had already gone into the exhibition, why postpone it over a handful of photographs?\nIt wasn't the number that mattered. Without permission to show them, we would have had to leave out a crucial part of the story.",
      'Why was the exhibition delayed?',
      <String>[
        'To improve picture quality',
        'To obtain essential rights',
        'To carry out more research',
      ],
      1,
      'Without permission 揭示延期是为了保留讲述所必需的图片。',
    ),
    Dialogue(
      '53ff028f46ed5bec9b977cb958ca4453fa78351d8a8e0d6fad1681a17fa1b0ae',
      5808,
      12725,
      2,
      "If we cut the number of weekend services, we could afford to keep every ticket office open.\nI'd sooner keep the trains running. We can manage with fewer staffed counters, provided someone is available to assist passengers.",
      'What compromise would the second speaker accept?',
      <String>[
        'Closing every counter',
        'Running fewer trains',
        'Reducing desks while retaining help',
      ],
      2,
      'provided 限定减少窗口的前提是仍有人员提供帮助。',
    ),
    Dialogue(
      '97cee8e1632d92e660eb66e8be38eb80afc07dacc97efeda5a1e074286a49c54',
      5068,
      14393,
      0,
      "Your review of the documentary was hardly enthusiastic. Did the unfamiliar subject put you off?\nQuite the reverse. I was fascinated by the material, which made the director's insistence on explaining every detail all the more frustrating.",
      'How does the reviewer feel?',
      <String>[
        'Grateful for detailed explanations',
        'Disappointed by the treatment of a promising topic',
        'Uninterested in the subject',
      ],
      1,
      'Quite the reverse 否定题材乏味这一推测，失望指向导演的处理方式。',
    ),
    Dialogue(
      'b8c96fb38535648ca290a672ab1d280e5fc3f1b3bd7f955f5498e10b5ee74854',
      6029,
      12833,
      1,
      "Had you been expecting such a sharp rise in library membership after the building was refurbished?\nWe'd hoped for one, but the figures barely moved until we extended opening hours to accommodate people working shifts.",
      'What brought about the increase?',
      <String>[
        'A publicity campaign',
        'An improved building',
        'A more flexible timetable',
      ],
      2,
      'barely moved until 表明改造初期人数没有明显变化，延时开放后才增长。',
    ),
    Dialogue(
      'f3b98c43496632ca423d31e589976f8159f51d679711b291bbbac7824555d272',
      5442,
      14376,
      2,
      "Are we committing ourselves to printing another edition, even though most readers seem to favour the digital version?\nOnly if the advance orders cover production. Failing that, we'll limit ourselves to the online version, whatever the committee prefers.",
      'When will a printed edition appear?',
      <String>[
        'If enough copies are ordered in advance',
        'If the committee requests one',
        'Once online sales decline',
      ],
      0,
      'Only if 是必要条件，委员会偏好不能替代预订量。',
    ),
    Dialogue(
      '60b1e9fdc21acfdc54971f950b8c7a33ee5dd029daca7a5f8e7dc33a80e2956e',
      5413,
      12406,
      0,
      "You must have been relieved when the judges chose a familiar design for the new bridge.\nRelieved is hardly the word. With so many imaginative alternatives on offer, I can't help feeling we've missed an opportunity.",
      'What does the second speaker imply?',
      <String>[
        'The judges took too great a risk.',
        'The design should have been more original.',
        'The city did not need a bridge.',
      ],
      1,
      '委婉否定 relieved，missed an opportunity 表示对保守选择感到遗憾。',
    ),
    Dialogue(
      'c1a554deae1538145ebc968b2a3bfb577697ba6c583baf14516f5b11644bc396',
      4891,
      12908,
      2,
      "I take it the entire team will be expected to travel to the conference, despite the expense.\nFar from it. Unless you're actually presenting a paper, you'll be joining remotely, and even speakers may opt to stay at home.",
      'Who is required to attend in person?',
      <String>['All delegates', 'Only the speakers', 'Nobody'],
      2,
      'even speakers may opt 表示演讲者也可以远程参加。',
    ),
  ],
};
