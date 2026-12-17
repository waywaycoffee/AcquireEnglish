import 'teaching_skill.dart';
import 'pilot_lessons.dart';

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
    TeachingSkill? skill,
    this.selected = 0,
    this.aliases = const [],
  }) : _skill = skill;
  final String id, phrase, meaning, scene, setup, line, question;
  final List<String> cues;
  final TeachingSkill? _skill;
  TeachingSkill? get skill => _skill ?? pilotSkill(id, phrase, scene);
  final int selected;
  final List<String> aliases;
  TeachingExample? get active => skill?.examples[selected];
  ChunkSense at(int cursor) {
    final all = skill?.examples;
    if (all == null) return this;
    final i = cursor % all.length;
    return ChunkSense(
      id,
      phrase,
      meaning,
      scene,
      setup,
      all[i].line,
      question,
      cues: cues,
      skill: skill,
      selected: i,
      aliases: aliases,
    );
  }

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
    cues: [
      'hat',
      'ball',
      'blocks',
      'toy',
      'toys',
      'floor',
      'book',
      'pencil',
      'keys',
      'pen',
    ],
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
    skill: walkSkill,
    aliases: const ['go for a walk'],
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
  'turn': ['turns', 'turned', 'turning'],
  'put': ['puts', 'putting'],
  'bring': ['brings', 'brought', 'bringing'],
  'run': ['runs', 'ran', 'running'],
  'come': ['comes', 'came', 'coming'],
  'go': ['goes', 'went', 'gone', 'going'],
  'ask': ['asks', 'asked', 'asking'],
  'call': ['calls', 'called', 'calling'],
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
  late final byCard = {for (final c in lessons) c.cardId: c};
  late final byWord = <String, List<ChunkSense>>{}..addAll(_wordIndex());
  Map<String, List<ChunkSense>> _wordIndex() {
    final index = <String, List<ChunkSense>>{};
    for (final c in lessons) {
      for (final w in c.phrase.split(' ').toSet()) {
        (index[w] ??= []).add(c);
      }
    }
    return index;
  }

  late final _starts = _buildIndex(lessons);
}

final defaultLibrary = ChunkLibrary(chunkCourse);

Map<String, List<ChunkSense>> _buildIndex(List<ChunkSense> lessons) {
  final index = <String, List<ChunkSense>>{};
  for (final c in lessons) {
    for (final expression in [c.phrase, ...c.aliases]) {
      final head = expression.split(' ').first.toLowerCase();
      for (final v in [head, ...?_forms[head]]) {
        (index[v] ??= []).add(c);
      }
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
      final expression =
          c.aliases.where((alias) {
            final head = alias.split(' ').first;
            return head == tokens[i] ||
                (_forms[head]?.contains(tokens[i]) ?? false);
          }).firstOrNull ??
          c.phrase;
      final parts = expression.toLowerCase().split(' ');
      int last = i + parts.length - 1;
      if (last >= tokens.length) continue;
      final separable = parts.length == 2 && _separable.contains(c.phrase);
      final split = separable && tokens[last] != parts.last;
      if (split) {
        final object = tokens[last];
        if (_determiners.contains(object) &&
            last + 2 < tokens.length &&
            _objects.contains(tokens[last + 1])) {
          last++;
        } else if (!_pronouns.contains(object) && !_objects.contains(object)) {
          continue;
        }
        last++;
        if (last >= tokens.length || tokens[last] != parts.last) continue;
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
      if (choices.length > 1) {
        final context = <String>{};
        for (int j = i - 1; j >= 0 && j >= i - 5; j--) {
          if (_boundary.hasMatch(raw[j])) break;
          context.add(tokens[j]);
        }
        for (int j = i + 1; j < tokens.length && j <= last + 5; j++) {
          if (j > last && _boundary.hasMatch(raw[j - 1])) break;
          context.add(tokens[j]);
        }
        if (c.id.startsWith('pick.') &&
            split &&
            tokens[i + 1] == 'it' &&
            i >= 2 &&
            _boundary.hasMatch(raw[i - 2]) &&
            {'hat', 'ball', 'pencil', 'toy', 'book'}.contains(tokens[i - 2]) &&
            tokens.sublist(i > 7 ? i - 7 : 0, i - 2).contains('dropped') &&
            !choices.any((s) => s.cues.any(context.contains))) {
          context.add(tokens[i - 2]);
        }
        final scores = {
          for (final sense in choices)
            sense: sense.cues.toSet().intersection(context).length,
        };
        final best = scores.values.reduce((a, b) => a > b ? a : b);
        if (best > 0)
          choices = choices.where((s) => scores[s] == best).toList();
      }
      yield ChunkHit(i, last + 1, choices, split);
      i = last;
      break;
    }
  }
}

List<ChunkSense> contextualLessons(String text, {ChunkLibrary? library}) => [
  for (final h in findChunks(text, library: library)) ...h.senses,
].toSet().toList();

final _boundary = RegExp(r'[.!?,;:]');
const _separable = {
  'pick up',
  'put on',
  'take off',
  'take out',
  'turn on',
  'turn off',
  'put down',
  'look up',
  'give back',
  'put away',
  'bring back',
  'call off',
  'try on',
  'turn down',
  'give up',
  'throw away',
  'wake up',
};
const _pronouns = {'me', 'you', 'him', 'her', 'them', 'us', 'it'};
const _determiners = {
  'the',
  'my',
  'your',
  'a',
  'his',
  'her',
  'our',
  'their',
  'an',
};
const _objects = {
  'pencil',
  'pen',
  'book',
  'books',
  'keys',
  'toy',
  'toys',
  'bag',
  'phone',
  'light',
  'lights',
  'coat',
  'shoes',
  'hat',
  'jacket',
  'word',
  'name',
  'radio',
  'tv',
  'music',
  'box',
  'ticket',
  'shirt',
  'socks',
  'dress',
  'trash',
  'dictionary',
};

String sourceForSense(String passage, ChunkSense sense, ChunkLibrary library) {
  for (final line in passage.split(RegExp(r'(?<=[.!?])\s+|[\r\n]+'))) {
    if (findChunks(
      line,
      library: library,
    ).any((h) => h.senses.any((c) => c.id == sense.id))) {
      return line.trim().length <= 240 ? line.trim() : sense.example;
    }
  }
  return '';
}

Map<int, ChunkHit> sceneMarks(List<String> tokens, ChunkLibrary library) {
  final marks = <int, ChunkHit>{};
  for (final hit in findChunks(tokens.join(' '), library: library)) {
    for (int i = hit.start; i < hit.end; i++) {
      if (!hit.split || i == hit.start || i == hit.end - 1) marks[i] = hit;
    }
  }
  return marks;
}
