/// First-class free-chat choices, shared by preparation, opening and context.
class FreeChatTopic {
  const FreeChatTopic(
    this.id,
    this.title,
    this.question,
    this.starter,
    this.followUps,
  );

  final String id;
  final String title;
  final String question;
  final String starter;
  final List<String> followUps;

  String get conversationPrompt =>
      'Topic: $title. Already asked: $question '
      'Listen to the last answer, including short replies. Respond to a specific '
      'detail, then ask ONE short new question about it. Follow topic changes. '
      'Answer learner questions first. Prepared questions are optional. '
      'Accept fragments in conversation. If there is a real error, gently '
      'recast one point without changing the meaning or requiring repetition. '
      'Avoid generic praise. Use about 20 spoken words. If stuck, offer a '
      'choice or a starter for the current question, not a full answer. '
      'Starter for the opening question only: $starter';

  static const List<FreeChatTopic> choices = <FreeChatTopic>[
    FreeChatTopic(
      'today',
      '今天的生活',
      'What was the best part of your day?',
      'The best part was…',
      <String>[
        'What made it special?',
        'What are you looking forward to tomorrow?',
      ],
    ),
    FreeChatTopic(
      'food',
      '美食与做饭',
      'What food could you eat every week?',
      'I could eat… every week because…',
      <String>['Do you cook it yourself?', 'What would you recommend I try?'],
    ),
    FreeChatTopic(
      'travel',
      '旅行与城市',
      'Where would you like to go on your next trip?',
      'I would like to visit…',
      <String>['What would you do there first?', 'Who would you travel with?'],
    ),
    FreeChatTopic(
      'hobbies',
      '兴趣与周末',
      'What do you enjoy doing in your free time?',
      'In my free time, I enjoy…',
      <String>[
        'How did you get into it?',
        'What would your perfect weekend look like?',
      ],
    ),
    FreeChatTopic(
      'work',
      '工作与学习',
      'What are you working on or learning these days?',
      'These days, I am learning…',
      <String>[
        'What do you find interesting about it?',
        'What has been the biggest challenge?',
      ],
    ),
    FreeChatTopic(
      'movies',
      '电影与音乐',
      'Have you watched or listened to anything good lately?',
      'Recently, I watched…',
      <String>[
        'What did you like about it?',
        'Would you recommend it to a friend?',
      ],
    ),
    FreeChatTopic(
      'friends',
      '朋友与家人',
      'Who do you enjoy spending time with?',
      'I enjoy spending time with…',
      <String>[
        'What do you usually do together?',
        'Tell me about a fun memory with them.',
      ],
    ),
    FreeChatTopic(
      'dreams',
      '计划与愿望',
      'What is something you would love to try?',
      'I would love to try…',
      <String>['Why does it interest you?', 'What could be your first step?'],
    ),
    FreeChatTopic(
      'anything',
      '随便聊聊',
      'What has been on your mind lately?',
      'I have been thinking about…',
      <String>[
        'How do you feel about that?',
        'What would you like to happen next?',
      ],
    ),
  ];
}
