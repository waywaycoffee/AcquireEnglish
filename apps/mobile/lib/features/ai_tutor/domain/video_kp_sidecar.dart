/// Precomputed knowledge-point sidecar for video highlights (contract §6).
class VideoKpAtom {
  const VideoKpAtom({
    required this.id,
    required this.startMs,
    required this.endMs,
    required this.lemma,
    required this.chunk,
    required this.gloss,
    required this.why,
    required this.example,
    this.cefr = '',
    this.quizSeedIds = const <String>[],
    this.cardLemma = '',
  });

  final String id;
  final int startMs;
  final int endMs;
  final String lemma;
  final String chunk;
  final String gloss;
  final String why;
  final String example;
  final String cefr;
  final List<String> quizSeedIds;
  final String cardLemma;

  factory VideoKpAtom.fromJson(Map<String, dynamic> json) {
    return VideoKpAtom(
      id: '${json['id'] ?? ''}'.trim(),
      startMs: _asInt(json['start_ms']),
      endMs: _asInt(json['end_ms']),
      lemma: '${json['lemma'] ?? ''}'.trim(),
      chunk: '${json['chunk'] ?? ''}'.trim(),
      gloss: '${json['gloss'] ?? ''}'.trim(),
      why: '${json['why'] ?? ''}'.trim(),
      example: '${json['example'] ?? ''}'.trim(),
      cefr: '${json['cefr'] ?? ''}'.trim(),
      quizSeedIds: (json['quiz_seed_ids'] as List<dynamic>?)
              ?.map((dynamic e) => '$e'.trim())
              .where((String s) => s.isNotEmpty)
              .toList(growable: false) ??
          const <String>[],
      cardLemma: '${json['card_lemma'] ?? ''}'.trim(),
    );
  }

  String formatTeachPackBlock() {
    final StringBuffer buf = StringBuffer();
    buf.writeln('【$lemma】${cefr.isEmpty ? '' : ' · $cefr'}'.trim());
    if (chunk.isNotEmpty) buf.writeln('锚点：$chunk');
    if (gloss.isNotEmpty) buf.writeln('释义：$gloss');
    if (why.isNotEmpty) buf.writeln('为什么：$why');
    if (example.isNotEmpty) buf.writeln('例句：$example');
    return buf.toString().trim();
  }
}

class VideoKpSidecar {
  const VideoKpSidecar({
    required this.materialId,
    required this.atoms,
    this.materialType = 'episode',
    this.teachPoint = '',
    this.clipStartMs = 0,
    this.timeBasis = 'series',
    this.qualityStatus = 'draft',
  });

  final String materialId;
  final String materialType;
  final String teachPoint;
  final int clipStartMs;
  final String timeBasis;
  final String qualityStatus;
  final List<VideoKpAtom> atoms;

  factory VideoKpSidecar.fromJson(Map<String, dynamic> json) {
    final List<VideoKpAtom> atoms = (json['atoms'] as List<dynamic>?)
            ?.whereType<Map>()
            .map(
              (Map raw) =>
                  VideoKpAtom.fromJson(Map<String, dynamic>.from(raw)),
            )
            .where((VideoKpAtom a) => a.id.isNotEmpty)
            .toList(growable: false) ??
        const <VideoKpAtom>[];
    return VideoKpSidecar(
      materialId: '${json['material_id'] ?? ''}'.trim(),
      materialType: '${json['material_type'] ?? 'episode'}'.trim(),
      teachPoint: '${json['teach_point'] ?? ''}'.trim(),
      clipStartMs: _asInt(json['clip_start_ms']),
      timeBasis: '${json['time_basis'] ?? 'series'}'.trim(),
      qualityStatus: '${json['quality_status'] ?? 'draft'}'.trim(),
      atoms: atoms,
    );
  }

  /// Strip `dh-hl-` prefix used by drama-highlight episode ids in the player.
  static String clipIdFromEpisodeId(String episodeId) {
    final String id = episodeId.trim();
    const String prefix = 'dh-hl-';
    if (id.startsWith(prefix) && id.length > prefix.length) {
      return id.substring(prefix.length);
    }
    return id;
  }

  /// Cue mid-point overlaps atom window (series absolute or clip-relative).
  bool atomOverlapsCue(VideoKpAtom atom, int lineStartMs, int lineEndMs) {
    final int mid = lineStartMs + ((lineEndMs - lineStartMs) ~/ 2);
    if (mid >= atom.startMs && mid <= atom.endMs) return true;
    if (timeBasis == 'series' && clipStartMs > 0) {
      final int relStart = atom.startMs - clipStartMs;
      final int relEnd = atom.endMs - clipStartMs;
      if (mid >= relStart && mid <= relEnd) return true;
    }
    return false;
  }

  bool atomMatchesExcerpt(VideoKpAtom atom, String excerpt) {
    final String en = excerpt.trim().toLowerCase();
    if (en.isEmpty) return false;
    final String chunk = atom.chunk.trim().toLowerCase();
    if (chunk.isNotEmpty && en.contains(chunk)) return true;
    // Soft: chunk tokens (≥3 chars) majority present.
    if (chunk.isNotEmpty) {
      final List<String> tokens = chunk
          .split(RegExp(r'[^a-z0-9]+'))
          .where((String t) => t.length >= 3)
          .toList(growable: false);
      if (tokens.length >= 2) {
        final int hits =
            tokens.where((String t) => en.contains(t)).length;
        if (hits * 2 >= tokens.length) return true;
      }
    }
    final String lemma = atom.lemma.trim().toLowerCase();
    if (lemma.length >= 3) {
      final RegExp re = RegExp('\\b${RegExp.escape(lemma)}\\w*\\b');
      if (re.hasMatch(en)) return true;
    }
    return false;
  }

  List<VideoKpAtom> atomsForCue({
    required String excerpt,
    int? lineStartMs,
    int? lineEndMs,
  }) {
    final List<VideoKpAtom> byText = atoms
        .where((VideoKpAtom a) => atomMatchesExcerpt(a, excerpt))
        .toList(growable: false);
    if (byText.isNotEmpty) return byText;
    if (lineStartMs == null || lineEndMs == null) {
      return const <VideoKpAtom>[];
    }
    return atoms
        .where(
          (VideoKpAtom a) => atomOverlapsCue(a, lineStartMs, lineEndMs),
        )
        .toList(growable: false);
  }

  /// Line startMs values that should show a free KP badge.
  /// Badges require a **text** hit so a wide time window does not mark every cue.
  Set<int> badgeStartMsForLines(
    Iterable<({int startMs, int endMs, String english})> lines,
  ) {
    final Set<int> out = <int>{};
    for (final ({int startMs, int endMs, String english}) line in lines) {
      final bool textHit = atoms.any(
        (VideoKpAtom a) => atomMatchesExcerpt(a, line.english),
      );
      if (textHit) out.add(line.startMs);
    }
    return out;
  }

  String? formatTeachPack({
    required String excerpt,
    int? lineStartMs,
    int? lineEndMs,
  }) {
    final List<VideoKpAtom> hit = atomsForCue(
      excerpt: excerpt,
      lineStartMs: lineStartMs,
      lineEndMs: lineEndMs,
    );
    if (hit.isEmpty) return null;
    final StringBuffer buf = StringBuffer();
    buf.writeln('预置知识点（未调用讲解模型）');
    if (teachPoint.isNotEmpty) {
      buf.writeln('本课焦点：$teachPoint');
    }
    buf.writeln();
    for (int i = 0; i < hit.length; i++) {
      if (i > 0) buf.writeln();
      buf.write(hit[i].formatTeachPackBlock());
    }
    return buf.toString().trim();
  }
}

int _asInt(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.round();
  return int.tryParse('$value'.trim()) ?? 0;
}
