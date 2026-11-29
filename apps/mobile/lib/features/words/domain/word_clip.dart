/// Film / teaching clip hit for a vocabulary card (PRD 影视语境片段).
class WordClipHit {
  const WordClipHit({
    required this.videoId,
    required this.videoTitle,
    required this.videoUrl,
    required this.clipStart,
    required this.clipEnd,
    required this.clipDuration,
    required this.before,
    required this.targetSentence,
    required this.targetWord,
    required this.targetPrefix,
    required this.targetSuffix,
    required this.after,
    required this.cefr,
    required this.sourceType,
    this.level = '',
    this.localVideoPath,
  });

  factory WordClipHit.fromJson(Map<String, dynamic> json) {
    final Map<String, dynamic> ctx = Map<String, dynamic>.from(
      (json['subtitle_context'] as Map?) ?? const <String, dynamic>{},
    );
    return WordClipHit(
      videoId: '${json['video_id'] ?? ''}',
      videoTitle: '${json['video_title'] ?? ''}',
      videoUrl: '${json['video_url'] ?? ''}',
      clipStart: (json['clip_start'] as num?)?.toDouble() ?? 0,
      clipEnd: (json['clip_end'] as num?)?.toDouble() ?? 0,
      clipDuration: (json['clip_duration'] as num?)?.toDouble() ?? 0,
      before: '${ctx['before'] ?? ''}',
      targetSentence: '${ctx['target_sentence'] ?? ''}',
      targetWord: '${ctx['target_word'] ?? ''}',
      targetPrefix: '${ctx['target_prefix'] ?? ''}',
      targetSuffix: '${ctx['target_suffix'] ?? ''}',
      after: '${ctx['after'] ?? ''}',
      cefr: '${json['cefr'] ?? ''}',
      sourceType: '${json['source_type'] ?? ''}',
      level: '${json['level'] ?? ''}',
    );
  }

  final String videoId;
  final String videoTitle;
  final String videoUrl;
  final double clipStart;
  final double clipEnd;
  final double clipDuration;
  final String before;
  final String targetSentence;
  final String targetWord;
  final String targetPrefix;
  final String targetSuffix;
  final String after;
  final String cefr;
  final String sourceType;
  final String level;

  /// Device-local file fallback (情景记忆 / imported episode).
  final String? localVideoPath;

  bool get hasStream =>
      videoUrl.trim().isNotEmpty || (localVideoPath ?? '').trim().isNotEmpty;

  String get mediaSource =>
      (localVideoPath ?? '').trim().isNotEmpty ? localVideoPath!.trim() : videoUrl.trim();

  WordClipHit copyWith({String? localVideoPath}) => WordClipHit(
        videoId: videoId,
        videoTitle: videoTitle,
        videoUrl: videoUrl,
        clipStart: clipStart,
        clipEnd: clipEnd,
        clipDuration: clipDuration,
        before: before,
        targetSentence: targetSentence,
        targetWord: targetWord,
        targetPrefix: targetPrefix,
        targetSuffix: targetSuffix,
        after: after,
        cefr: cefr,
        sourceType: sourceType,
        level: level,
        localVideoPath: localVideoPath ?? this.localVideoPath,
      );
}

class WordClipSearchResult {
  const WordClipSearchResult({
    required this.hit,
    this.reasonCode,
    this.clip,
  });

  factory WordClipSearchResult.fromJson(Map<String, dynamic> json) {
    final Object? raw = json['clip'];
    return WordClipSearchResult(
      hit: json['hit'] == true,
      reasonCode: json['reason_code'] as String?,
      clip: raw is Map
          ? WordClipHit.fromJson(Map<String, dynamic>.from(raw))
          : null,
    );
  }

  final bool hit;
  final String? reasonCode;
  final WordClipHit? clip;

  String get reasonMessage {
    switch (reasonCode) {
      case 'LEVEL_MISMATCH':
        return '有该词的例句，但不匹配当前学段，可换学段后再试';
      case 'COPYRIGHT_BLOCKED':
        return '唯一命中片段未通过版权审查，暂不可用';
      case 'NO_MATCH':
        return '字幕库暂无该词的影视例句';
      default:
        return '暂时找不到影视例句';
    }
  }
}
