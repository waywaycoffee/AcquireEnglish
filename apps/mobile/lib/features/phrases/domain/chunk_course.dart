/// Original lessons. Stable IDs are independent of spelling and lesson order.
class ChunkSense {
  const ChunkSense(
    this.id,
    this.phrase,
    this.meaning,
    this.scene,
    this.setup,
    this.line,
    this.question, {
    this.cues = const [],
  });
  final String id, phrase, meaning, scene, setup, line, question;
  final List<String> cues;
  String get cardId => "phrase-chunk-v1-$id";
  String get example => line.replaceAll('[', '').replaceAll(']', '');
  String get blank => line.replaceAll(RegExp(r'\[[^\]]+\]'), '___');
  String get answer =>
      RegExp(r'\[([^\]]+)\]').allMatches(line).map((m) => m[1]!).join(' … ');
}

const school = '校园', home = '家庭', travel = '出行';
const chunkCourse = <ChunkSense>[
  ChunkSense(
    'pick.collect',
    'pick up',
    '开车接人',
    school,
    'Class ends at four.',
    'Can you [pick] me [up] after school?',
    'Who can pick you up at the station?',
    cues: [
      'school',
      'station',
      'airport',
      'me',
      'him',
      'her',
      'us',
      'them',
      'you',
    ],
  ),
  ChunkSense(
    'pick.lift',
    'pick up',
    '捡起物品',
    home,
    'A pencil rolls under the chair.',
    'Please [pick] the pencil [up].',
    'What did you pick up from the floor?',
    cues: ['toy', 'toys', 'floor', 'book', 'pencil', 'keys', 'pen'],
  ),
  ChunkSense(
    'pick.learn',
    'pick up',
    '自然学会',
    travel,
    'We spend the summer in Rome.',
    'We [pick up] some Italian on the trip.',
    'What can you pick up from a movie?',
    cues: [
      'english',
      'spanish',
      'italian',
      'french',
      'language',
      'chinese',
      'words',
    ],
  ),
  ChunkSense(
    'look.after',
    'look after',
    '照顾',
    home,
    'Mom is working late.',
    'I can [look after] the baby.',
    'Who looks after your pet?',
  ),
  ChunkSense(
    'look.for',
    'look for',
    '寻找',
    travel,
    'My ticket is missing.',
    'Help me [look for] my ticket.',
    'What do you often look for?',
  ),
  ChunkSense(
    'give.up',
    'give up',
    '放弃',
    school,
    'The puzzle is hard.',
    "I will not [give up].",
    'What keeps you from giving up?',
  ),
  ChunkSense(
    'decision',
    'make a decision',
    '做决定',
    school,
    'We can join only one club.',
    'We need to [make a decision] today.',
    'When must you make a decision?',
  ),
  ChunkSense(
    'break',
    'take a break',
    '休息一下',
    travel,
    'We have walked for an hour.',
    "Let's [take a break] by the lake.",
    'Where would you take a break?',
  ),
  ChunkSense(
    'homework',
    'do homework',
    '做作业',
    school,
    'The library is quiet.',
    'We [do homework] here together.',
    'Where do you do homework?',
  ),
  ChunkSense(
    'bed',
    'make the bed',
    '整理床铺',
    home,
    'My room is a mess.',
    'I [make the bed] before breakfast.',
    'When do you make the bed?',
  ),
  ChunkSense(
    'bus',
    'catch a bus',
    '赶公交车',
    travel,
    'The museum is far away.',
    'We can [catch a bus] outside.',
    'Where can we catch a bus?',
  ),
  ChunkSense(
    'shower',
    'take a shower',
    '淋浴',
    home,
    'I am hot after the game.',
    'I want to [take a shower].',
    'When do you take a shower?',
  ),
  ChunkSense(
    'attention',
    'pay attention to',
    '注意',
    school,
    'The teacher draws a map.',
    'Please [pay attention to] the arrows.',
    'What should we pay attention to in class?',
  ),
  ChunkSense(
    'time',
    'save time',
    '节省时间',
    travel,
    'The line is long.',
    'Online tickets [save time].',
    'How can you save time on a trip?',
  ),
  ChunkSense(
    'mistake',
    'make a mistake',
    '犯错',
    school,
    'This is my first test.',
    'It is OK to [make a mistake].',
    'What do you do when you make a mistake?',
  ),
  ChunkSense(
    'walk',
    'take a walk',
    '散步',
    home,
    'Dinner is over.',
    "Let's [take a walk] together.",
    'Who takes a walk with you?',
  ),
  ChunkSense(
    'photos',
    'take photos',
    '拍照',
    travel,
    'The sun is setting.',
    'Can we [take photos] here?',
    'Where do you like to take photos?',
  ),
  ChunkSense(
    'dishes',
    'do the dishes',
    '洗餐具',
    home,
    'Dad cooked tonight.',
    'I will [do the dishes].',
    'Who does the dishes at home?',
  ),
  ChunkSense(
    'good',
    'be good at',
    '擅长',
    school,
    'Our band needs a singer.',
    'I [am good at] singing.',
    'What are you good at?',
  ),
  ChunkSense(
    'proud',
    'be proud of',
    '为……自豪',
    home,
    'My sister wins a medal.',
    'We [are proud of] her.',
    'Who are you proud of?',
  ),
  ChunkSense(
    'ready',
    'be ready for',
    '准备好',
    travel,
    'The bags are packed.',
    'We [are ready for] the trip.',
    'Are you ready for the flight?',
  ),
  ChunkSense(
    'interested',
    'be interested in',
    '对……感兴趣',
    school,
    'There is a science fair.',
    'I [am interested in] robots.',
    'What are you interested in?',
  ),
  ChunkSense(
    'afraid',
    'be afraid of',
    '害怕',
    home,
    'Thunder shakes the windows.',
    'My dog [is afraid of] thunder.',
    'What is your pet afraid of?',
  ),
  ChunkSense(
    'late',
    'be late for',
    '迟到',
    school,
    'The bell rings.',
    'I [am late for] class.',
    'How often are you late for school?',
  ),
  ChunkSense(
    'front',
    'in front of',
    '在……前面',
    travel,
    'We need a meeting place.',
    'Meet me [in front of] the hotel.',
    'What is in front of your home?',
  ),
  ChunkSense(
    'way',
    'on the way to',
    '在去……的路上',
    travel,
    'We have time for a snack.',
    "We stop [on the way to] the airport.",
    'What do you see on the way to school?',
  ),
  ChunkSense(
    'mind',
    'would you mind',
    '委婉请求',
    home,
    'The room is warm.',
    '[Would you mind] opening the window?',
    'How would you ask a friend to close the door?',
  ),
  ChunkSense(
    'about',
    'how about',
    '提出建议',
    school,
    'We have a free afternoon.',
    '[How about] playing tennis?',
    'Can you suggest another sport?',
  ),
  ChunkSense(
    'like',
    'I would like',
    '礼貌表达想要',
    travel,
    'The waiter brings a menu.',
    '[I would like] a glass of water.',
    'What would you like to order?',
  ),
  ChunkSense(
    'help',
    'can I help',
    '主动帮忙',
    home,
    'Dad is carrying heavy bags.',
    '[Can I help] you with those bags?',
    'How could you offer to help?',
  ),
];

final _forms = <String, List<String>>{
  'wait': ['waits', 'waiting', 'waited'],
  'walk': ['walks', 'walked', 'walking'],
  'figure': ['figures', 'figured', 'figuring'],
  'feel': ['feels', 'felt', 'feeling'],
  'get': ['gets', 'got', 'getting', 'gotten'],
  'pick': ['picks', 'picked', 'picking'],
  'look': ['looks', 'looked', 'looking'],
  'give': ['gives', 'gave', 'given', 'giving'],
  'make': ['makes', 'made', 'making'],
  'do': ['does', 'did', 'done', 'doing'],
  'take': ['takes', 'took', 'taken', 'taking'],
  'catch': ['catches', 'caught', 'catching'],
  'save': ['saves', 'saved', 'saving'],
  'pay': ['pays', 'paid', 'paying'],
  'be': ['am', 'is', 'are', 'was', 'were', 'being', 'been'],
};
final _words = RegExp("[a-z]+(?:'[a-z]+)?", caseSensitive: false);

class ChunkHit {
  const ChunkHit(this.start, this.end, this.senses, this.split);
  final int start, end;
  final List<ChunkSense> senses;
  final bool split;
}

class ChunkLibrary {
  ChunkLibrary(List<ChunkSense> rows) : lessons = List.unmodifiable(rows);
  final List<ChunkSense> lessons;
  late final _starts = _buildIndex(lessons);
}

final defaultLibrary = ChunkLibrary(chunkCourse);

Map<String, List<ChunkSense>> _buildIndex(List<ChunkSense> lessons) {
  final index = <String, List<ChunkSense>>{};
  for (final c in lessons) {
    final head = c.phrase.split(' ').first.toLowerCase();
    for (final v in [head, ...?_forms[head]]) {
      (index[v] ??= []).add(c);
    }
  }
  for (final group in index.values) {
    group.sort((a, b) => b.phrase.length.compareTo(a.phrase.length));
  }
  return index;
}

/// Token offsets match the subtitle renderer. Never cross a sentence boundary.
Iterable<ChunkHit> findChunks(String text, {ChunkLibrary? library}) sync* {
  final raw = text.trim().split(RegExp(r'\s+'));
  final tokens = raw
      .map(
        (s) =>
            _words
                .firstMatch(s.replaceAll("’", "'"))
                ?.group(0)
                ?.toLowerCase() ??
            '',
      )
      .toList();
  for (int i = 0; i < tokens.length; i++) {
    final group = (library ?? defaultLibrary)._starts[tokens[i]];
    if (group == null) continue;
    for (final c in group) {
      final parts = c.phrase.toLowerCase().split(' ');
      int last = i + parts.length - 1;
      if (last >= tokens.length) continue;
      final pick = c.phrase == 'pick up';
      if (pick && tokens[last] != 'up') {
        const objects = {
          'me',
          'you',
          'him',
          'her',
          'them',
          'us',
          'it',
          'toys',
          'keys',
          'books',
        };
        if (!objects.contains(tokens[last])) {
          if (!{
            'the',
            'my',
            'your',
            'a',
            'his',
            'her',
            'our',
          }.contains(tokens[last]))
            continue;
          last++;
          if (last >= tokens.length ||
              !{
                'pencil',
                'pen',
                'book',
                'books',
                'keys',
                'toy',
                'toys',
                'bag',
              }.contains(tokens[last]))
            continue;
        }
        last++;
        if (last >= tokens.length || tokens[last] != 'up') continue;
      } else if (!parts
          .asMap()
          .entries
          .skip(1)
          .every((p) => tokens[i + p.key] == p.value)) {
        continue;
      }
      if (raw.sublist(i, last).any((s) => s.contains(RegExp(r'[.!?,;:]'))))
        continue;
      List<ChunkSense> choices = group
          .where((x) => x.phrase.toLowerCase() == c.phrase.toLowerCase())
          .toList();
      if (pick) {
        final context = <String>{};
        for (int j = i + 1; j < tokens.length && j <= last + 4; j++) {
          context.add(tokens[j]);
          if (raw[j].contains(RegExp(r'[.!?,;:]'))) break;
        }
        final likely = choices
            .where((s) => s.cues.any(context.contains))
            .toList();
        if (likely.isNotEmpty) choices = likely;
      }
      yield ChunkHit(i, last + 1, choices, pick && last > i + 1);
      i = last;
      break;
    }
  }
}

List<ChunkSense> contextualLessons(String text, {ChunkLibrary? library}) => [
  for (final h in findChunks(text, library: library)) ...h.senses,
].toSet().toList();
