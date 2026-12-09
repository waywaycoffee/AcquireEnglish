/// First-party scenario dialogue task from `/api/learning/tasks`.
class LearningScenario {
  const LearningScenario({
    required this.id,
    required this.title,
    required this.goal,
    required this.prompt,
    this.difficulty = 'B1',
  });

  factory LearningScenario.fromJson(Map<String, dynamic> json) {
    return LearningScenario(
      id: '${json['id'] ?? ''}'.trim(),
      title: '${json['title'] ?? ''}'.trim(),
      goal: '${json['goal'] ?? ''}'.trim(),
      prompt: '${json['prompt'] ?? ''}'.trim(),
      difficulty: '${json['difficulty'] ?? 'B1'}'.trim().isEmpty
          ? 'B1'
          : '${json['difficulty']}'.trim(),
    );
  }

  final String id;
  final String title;
  final String goal;
  final String prompt;
  final String difficulty;

  /// Grounded in this episode's subtitles (current line or the whole episode).
  bool get isVideoGrounded => id == 'video_line' || id == 'episode_story';

  bool get isFreeChat => id == 'freechat';

  /// Voice Q&A with the digital-human companion (随时问伴读, simplex hold-to-talk).
  bool get isTutorQa => id == 'tutor_qa';

  /// Alias: content-module anytime companion (same seed id).
  bool get isAskAnytimeCompanion => isTutorQa;

  /// Open-ended chat (no video line drill): freechat or anytime companion Q&A.
  bool get isOpenChat => isFreeChat || isTutorQa;

  /// Offline fallback when the API is unreachable.
  static const List<LearningScenario> seeds = <LearningScenario>[
    LearningScenario(
      id: 'freechat',
      title: '自由闲聊',
      goal: '用自然英语随便聊日常、兴趣或当下想法，外教像朋友一样接话并纠错',
      prompt:
          'Chat naturally in English about the learner\'s day, hobbies, or whatever is on their mind. '
          'Speak 1–3 sentences at a time and ask one natural follow-up. Match their level and gently '
          'add a few new expressions. Do not turn the chat into an exam or interrupt every sentence. '
          'If they get stuck, give a keyword hint—not the full answer. About every 5 turns, give '
          '2–3 focused improvements with more natural native alternatives.',
      difficulty: 'B1',
    ),
    LearningScenario(
      id: 'tutor_qa',
      title: '随时问伴读',
      goal: '按住说话轮流提问：词义、语法、用法、怎么说；伴读简短解答、轻纠错并给一句例句，不打断主学习',
      prompt:
          'Ask me anything about English — a word, grammar point, usage, or how to say something. '
          'I am your anytime companion (not a formal lesson): answer briefly, give one short example, '
          'correct only the most important issue with a reason and a more natural phrasing, '
          'then wait for your next question. One question at a time; let the learner try first.',
      difficulty: 'B1',
    ),
    LearningScenario(
      id: 'greetings_a1',
      title: '简单打招呼',
      goal: '用一两句问候并回答名字或近况',
      prompt: 'Say hello and tell me your name. Then answer one easy question.',
      difficulty: 'A1',
    ),
    LearningScenario(
      id: 'weekend',
      title: '描述周末',
      goal: '说清过去的活动、同行的人以及自己的感受或原因',
      prompt:
          'Tell me about your last weekend. What did you do, who with, and how did you feel?',
      difficulty: 'A2',
    ),
    LearningScenario(
      id: 'restaurant',
      title: '在餐厅点餐',
      goal: '说明餐点和数量、饮品，再提出一个要求或问题',
      prompt:
          'Role-play a cafe. You are the server; the learner orders. Speak first with one natural '
          'line, wait for their reply, and advance realistically (maybe a sold-out item). Do not dump '
          'a full script. Afterward, note clear phrasing, unnatural errors, better alternatives, '
          'and useful cafe phrases.',
      difficulty: 'A2',
    ),
    LearningScenario(
      id: 'directions_a2',
      title: '问路与指路',
      goal: '问怎么去一个地方，并听懂简单指路',
      prompt:
          'Ask for directions to the nearest subway station, then confirm one detail.',
      difficulty: 'A2',
    ),
    LearningScenario(
      id: 'hotel',
      title: '办理酒店入住',
      goal: '说明已有预订、提供必要信息，再询问一项住宿信息',
      prompt:
          'Role-play hotel check-in. You are the receptionist; the learner is the guest. Start with '
          'one line, wait, and keep the interaction real. End with clear points, key errors, '
          'more natural lines, and 8–10 stay-related phrases worth remembering.',
      difficulty: 'B1',
    ),
    LearningScenario(
      id: 'video_line',
      title: '视频当前句对话',
      goal: '围绕视频当前英文字幕自然多说几句，并回应外教追问',
      prompt:
          'Talk about the current video line. Paraphrase it, then answer follow-ups.',
      difficulty: 'B1',
    ),
    LearningScenario(
      id: 'opinion_b1',
      title: '表达看法',
      goal: '对一个日常话题给出观点并说明一个理由',
      prompt:
          'Share your opinion about learning English with apps, and give one reason.',
      difficulty: 'B1',
    ),
    LearningScenario(
      id: 'episode_story',
      title: '本集剧情对话',
      goal: '用这一集的人物、情节和台词聊五分钟：先复述发生了什么，再说说自己的看法',
      prompt:
          'The learner has just finished this episode. Ground the chat in the episode subtitles: ask '
          'what happened, who did what, and why, then let them retell a short part in their own words. '
          'Correct only the most important issue, give one more natural way to say it, and keep going. '
          'About every four turns, ask for their own opinion about the story or a character.',
      difficulty: 'B1',
    ),
    LearningScenario(
      id: 'exam_interview',
      title: '考试口语考官',
      goal: '模拟考官提问：自我介绍、观点表达与追问，并给出简短纠错',
      prompt:
          'You are an English oral-exam examiner. Ask one question at a time (warm-up then opinion), '
          'score strictly against exam criteria without inflating marks, briefly correct the most '
          'score-hurting issue, give a stronger model answer with why it is better, then continue.',
      difficulty: 'B2',
    ),
    LearningScenario(
      id: 'exam_describe',
      title: '考试看图/话题描述',
      goal: '用完整段落描述一个熟悉话题，考官追问细节',
      prompt:
          'Ask me to describe a familiar topic for one minute, then ask two follow-up questions '
          'like an oral exam examiner.',
      difficulty: 'B1',
    ),
    LearningScenario(
      id: 'debate_b2',
      title: '简短辩论',
      goal: '对一个争议话题给出立场，并回应一次反驳',
      prompt:
          'Take a side on remote work vs office work. Defend it, then answer one counter-argument.',
      difficulty: 'B2',
    ),
  ];
}
