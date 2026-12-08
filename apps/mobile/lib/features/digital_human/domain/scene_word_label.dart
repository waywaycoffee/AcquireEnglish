/// A recognized object/word label from a scene photo (live-style chip).
class SceneWordLabel {
  const SceneWordLabel({
    required this.word,
    this.phonetic = '',
    this.chinese = '',
    this.confidence = 0,
    this.anchorX = 0.5,
    this.anchorY = 0.42,
    this.source = 'local',
    this.scene = '',
    this.corpus = const <String, dynamic>{},
  });

  factory SceneWordLabel.fromJson(Map<String, dynamic> json) {
    final Object? rawCorpus = json['corpus'];
    return SceneWordLabel(
      word: (json['word'] as String? ?? '').trim().toLowerCase(),
      phonetic: (json['phonetic'] as String? ?? '').trim(),
      chinese: (json['chinese'] as String? ?? '').trim(),
      confidence: (json['confidence'] as num?)?.toDouble() ?? 0,
      anchorX: (json['anchor_x'] as num?)?.toDouble() ?? 0.5,
      anchorY: (json['anchor_y'] as num?)?.toDouble() ?? 0.42,
      source: (json['source'] as String? ?? 'cloud').trim(),
      scene: (json['scene'] as String? ?? '').trim(),
      corpus: rawCorpus is Map<String, dynamic>
          ? rawCorpus
          : (rawCorpus is Map
              ? Map<String, dynamic>.from(rawCorpus)
              : const <String, dynamic>{}),
    );
  }

  final String word;
  final String phonetic;
  final String chinese;
  final double confidence;

  /// Normalized 0–1 position for floating chip on the photo.
  final double anchorX;
  final double anchorY;

  /// `local` (ML Kit) or `cloud` (VL refine).
  final String source;

  /// Coarse life setting from VL (home/kitchen/outdoor/park/street/…).
  final String scene;

  /// Unified corpus pack from `/learning/corpus/retrieve` (empty if not hit).
  final Map<String, dynamic> corpus;

  bool get hasCorpus => corpus['matched'] == true;

  SceneWordLabel copyWith({
    String? word,
    String? phonetic,
    String? chinese,
    double? confidence,
    double? anchorX,
    double? anchorY,
    String? source,
    String? scene,
    Map<String, dynamic>? corpus,
  }) {
    return SceneWordLabel(
      word: word ?? this.word,
      phonetic: phonetic ?? this.phonetic,
      chinese: chinese ?? this.chinese,
      confidence: confidence ?? this.confidence,
      anchorX: anchorX ?? this.anchorX,
      anchorY: anchorY ?? this.anchorY,
      source: source ?? this.source,
      scene: scene ?? this.scene,
      corpus: corpus ?? this.corpus,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'word': word,
        'phonetic': phonetic,
        'chinese': chinese,
        'confidence': confidence,
        'anchor_x': anchorX,
        'anchor_y': anchorY,
        'source': source,
        'scene': scene,
        'corpus': corpus,
      };
}
