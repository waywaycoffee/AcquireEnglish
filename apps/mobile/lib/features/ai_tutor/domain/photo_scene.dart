import '../../phrases/domain/chunk_course.dart';

// These are practice suggestions. Neither an action nor a spatial relationship
// can be inferred from an object label alone.
const _links = <String, String>{
  'ball football basketball soccer toy block doll teddy pencil pen crayon hat key coin leaf eraser sock':
      'pick.lift look.for',
  'book notebook desk schoolbag backpack ruler paper':
      'homework look.for pick.lift',
  'dog puppy cat kitten rabbit pet bird fish plant flower baby': 'look.after',
  'park tree shoe sneaker path garden bicycle street': 'walk ready',
  'bed pillow blanket bedroom mattress': 'bed',
  'soap towel bathroom shower': 'shower',
  'bowl plate dish cup spoon fork sink kitchen mug glass': 'dishes',
  'bus station stop': 'bus late',
  'car taxi van airport': 'pick.collect way',
  'school classroom student teacher': 'homework attention late',
  'clock watch timer': 'time late',
  'camera phone smartphone picture photograph': 'photos',
  'guitar piano song music radio television tv': 'interested good pick.learn',
  'sofa couch chair bench': 'break',
  'apple banana orange fruit sandwich bread food cake water milk juice':
      'like about',
  'door window tissue napkin': 'mind',
  'bag box basket suitcase': 'help ready',
  'puzzle game chess': 'give.up mistake',
  'drawing painting art medal': 'proud good',
  'map road sign arrow': 'attention way decision',
  'star moon night': 'afraid interested',
};
final _byObject = {
  for (final group in _links.entries)
    for (final word in group.key.split(' ')) word: group.value.split(' '),
};
String objectKey(String input) {
  final s = input.toLowerCase().trim().split(RegExp(r'\s+')).last;
  if (s == 'knives') return 'knife';
  if (s == 'buses') return 'bus';
  if (s == 'dishes') return 'dish';
  if (s.endsWith('ies')) return '${s.substring(0, s.length - 3)}y';
  return s.endsWith('s') && !s.endsWith('ss') && s != 'bus' && s != 'scissors'
      ? s.substring(0, s.length - 1)
      : s;
}

bool cautiousPhoto(Iterable<String> words) => words.any(
  (w) => w
      .toLowerCase()
      .split(RegExp('[^a-z]+'))
      .any(
        (v) => const {
          'snake',
          'wasp',
          'hornet',
          'bee',
          'beehive',
          'hive',
          'fire',
          'flame',
          'cliff',
          'waterfall',
          'knife',
          'scissors',
          'gun',
          'stove',
          'traffic',
          'medicine',
          'socket',
          'lighter',
          'saw',
          'razor',
          'candle',
        }.contains(objectKey(v)),
      ),
);
// Build once per library snapshot, retaining the exact matching example.
final _indexes = Expando<Map<String, Map<String, ChunkSense>>>();
Map<String, Map<String, ChunkSense>> _photoIndex(ChunkLibrary lib) {
  final index = <String, Map<String, ChunkSense>>{};
  for (final c in lib.lessons) {
    if (!c.id.startsWith('ext.factory.') || c.skill == null) continue;
    for (final pair in c.skill!.examples.indexed) {
      final (i, sample) = pair;
      final sense = c.at(i);
      for (final token in RegExp(
        r'[a-z]+',
      ).allMatches(sample.english.toLowerCase())) {
        final key = objectKey(token.group(0)!);
        if (key.length < 3 ||
            const {
              'the',
              'this',
              'that',
              'and',
              'with',
              'have',
              'you',
              'for',
              'are',
              'our',
              'from',
              'can',
              'what',
              'your',
              'her',
              'his',
            }.contains(key))
          continue;
        (index[key] ??= {}).putIfAbsent(c.id, () => sense);
      }
    }
  }
  return index;
}

List<ChunkSense> photoMatches(
  ChunkLibrary library,
  List<String> words, {
  Set<String> due = const {},
}) {
  if (cautiousPhoto(words)) return [];
  final ids = <String>{
    for (final w in words) ...?_byObject[objectKey(w)],
    if (words.length > 1) 'front',
  };
  if (ids.isEmpty && words.isNotEmpty) ids.add('look.for');
  final index = _indexes[library] ??= _photoIndex(library);
  final linked = <String, ChunkSense>{
    for (final word in words) ...?index[objectKey(word)],
  };
  final items = [
    ...linked.values,
    for (final id in ids)
      if (library.byCard['phrase-chunk-v1-$id'] case final c?) c,
  ];
  return [
    for (final priority in [true, false])
      for (final c in items)
        if (due.contains(c.cardId) == priority) c,
  ];
}

String practiceLine(ChunkSense c, String word) {
  final noun = word.trim().toLowerCase();
  if (!RegExp(r"^[a-z][a-z -]{0,36}$").hasMatch(noun)) return c.example;
  return switch (c.id) {
    'pick.lift' => 'Pick up the $noun.',
    'look.for' => 'Can you look for the $noun?',
    'look.after' => 'Who can look after the $noun?',
    'photos' => 'Let’s take photos of the $noun.',
    'attention' => 'Pay attention to the $noun.',
    'interested' => 'Are you interested in the $noun?',
    'front' => 'What could go in front of the $noun?',
    _ => c.example,
  };
}

/// Keep phrases intact when a recording exists. Otherwise read their
/// component words in order using existing Word Atlas recordings.
Future<void> playPhotoLabel(
  String text, {
  required Map<String, String> clips,
  required Future<String?> Function(String) cached,
  required Future<void> Function(String, String) play,
  required bool Function() current,
}) async {
  final label = text.trim().toLowerCase();
  final parts = label.split(RegExp(r'[ -]+'));
  if (parts.isEmpty ||
      parts.length > 8 ||
      !parts.every((w) => RegExp(r"^[a-z']{1,40}$").hasMatch(w)))
    throw const FormatException('Unsupported label');
  Future<bool> tryPlay(String key, String? url) async {
    if (!current()) return true;
    if (url == null || url.isEmpty) return false;
    try {
      await play(key, url);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<String?> probe(String key) async {
    try {
      return await cached(key);
    } catch (_) {
      return null;
    }
  }

  if (parts.length > 1) {
    if (await tryPlay(label, clips[label])) return;
    if (await tryPlay(label, await probe(label))) return;
  }
  for (final w in parts) {
    if (!current()) return;
    final us =
        'https://acquireenglish.curlhairai.com/media/misc/word_atlas/audio/us/$w.mp3';
    if (await tryPlay(w, clips[w])) continue;
    if (clips[w] != us && await tryPlay(w, us)) continue;
    if (await tryPlay(w, await probe(w))) continue;
    if (await tryPlay(w, us.replaceFirst('/us/', '/uk/'))) continue;
    throw StateError('No recording');
  }
}
