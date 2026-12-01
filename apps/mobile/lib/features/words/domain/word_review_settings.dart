/// Daily Ebbinghaus-style word plan + which practice modes run in a session.
enum WordPracticeMode {
  /// Flip card + self grade (认记).
  recognize,

  /// Audio only → recall meaning (听音).
  listen,

  /// Type the English spelling from Chinese/definition (拼写).
  spell,

  /// Listen + shadow the pronunciation (发音跟读).
  speak,

  /// Confusable / near-miss discrimination (辨异).
  contrast,

  /// Illustration + cloze sentence (看图补句 · Word Atlas).
  picture,
}

extension WordPracticeModeX on WordPracticeMode {
  String get label => switch (this) {
    WordPracticeMode.recognize => '认记',
    WordPracticeMode.listen => '听音',
    WordPracticeMode.spell => '拼写',
    WordPracticeMode.speak => '发音跟读',
    WordPracticeMode.contrast => '辨异',
    WordPracticeMode.picture => '看图补句',
  };

  String get hint => switch (this) {
    WordPracticeMode.recognize => '看词回想释义，自评难度',
    WordPracticeMode.listen => '只听发音，识别单词与释义',
    WordPracticeMode.spell => '根据中文释义默写英文单词',
    WordPracticeMode.speak => '听示范后跟读，再自评',
    WordPracticeMode.contrast => '对比易混词，分清形义差异',
    WordPracticeMode.picture => '看插画补全例句中的单词',
  };

  static WordPracticeMode? tryParse(String? raw) {
    switch (raw) {
      case 'recognize':
        return WordPracticeMode.recognize;
      case 'listen':
        return WordPracticeMode.listen;
      case 'spell':
        return WordPracticeMode.spell;
      case 'speak':
        return WordPracticeMode.speak;
      case 'contrast':
        return WordPracticeMode.contrast;
      case 'picture':
        return WordPracticeMode.picture;
      default:
        return null;
    }
  }
}

enum WordRecallStyle { flashcard, multipleChoice }

/// Pipeline steps inside 「今日新学」NewWordSession (认→选→拼→句→扩).
/// Enum name `browse` is kept for settings migration; legacy 刷/browse both parse.
enum NewWordPipelineStep {
  browse,
  select,
  spell,
  sentence,
  expand,
}

extension NewWordPipelineStepX on NewWordPipelineStep {
  String get label => switch (this) {
        NewWordPipelineStep.browse => '认',
        NewWordPipelineStep.select => '选',
        NewWordPipelineStep.spell => '拼',
        NewWordPipelineStep.sentence => '句',
        NewWordPipelineStep.expand => '扩',
      };

  String get hint => switch (this) {
        NewWordPipelineStep.browse => '精讲词卡认词，FSRS 自评后自动下一词',
        NewWordPipelineStep.select => '释义四选一，巩固词义',
        NewWordPipelineStep.spell => '横线填空拼写',
        NewWordPipelineStep.sentence => '原句挖空 / 跟读',
        NewWordPipelineStep.expand => '词根词缀扩展',
      };

  /// Absolute stage index used by [NewWordSession].
  int get stageIndex => index;

  static NewWordPipelineStep? tryParse(String? raw) {
    switch (raw) {
      case 'browse':
      case '刷':
      case '认':
        return NewWordPipelineStep.browse;
      case 'select':
      case '选':
        return NewWordPipelineStep.select;
      case 'spell':
      case '拼':
        return NewWordPipelineStep.spell;
      case 'sentence':
      case '句':
        return NewWordPipelineStep.sentence;
      case 'expand':
      case '扩':
        return NewWordPipelineStep.expand;
      default:
        return null;
    }
  }
}

class WordReviewSettings {
  const WordReviewSettings({
    this.recallStyle = WordRecallStyle.flashcard,
    this.requireSpelling = false,
    this.dailyNewLimit = 20,
    this.dailyReviewLimit = 50,
    this.showWordRoots = true,
    this.enabledModes = const <WordPracticeMode>[
      WordPracticeMode.recognize,
      WordPracticeMode.listen,
    ],
    this.enabledNewWordSteps = const <NewWordPipelineStep>[
      NewWordPipelineStep.browse,
      NewWordPipelineStep.select,
      NewWordPipelineStep.spell,
      NewWordPipelineStep.sentence,
      NewWordPipelineStep.expand,
    ],
  });

  final WordRecallStyle recallStyle;
  final bool requireSpelling;
  final int dailyNewLimit;
  final int dailyReviewLimit;

  /// Auto-show root breakdown on review / lookup / detail (default on).
  final bool showWordRoots;
  final List<WordPracticeMode> enabledModes;

  /// Which 认选拼句扩 steps run in the new-word pipeline.
  final List<NewWordPipelineStep> enabledNewWordSteps;

  static const WordReviewSettings defaults = WordReviewSettings();

  List<WordPracticeMode> get orderedModes {
    final List<WordPracticeMode> all = WordPracticeMode.values;
    return all.where(enabledModes.contains).toList(growable: false);
  }

  bool isEnabled(WordPracticeMode mode) => enabledModes.contains(mode);

  bool isNewWordStepEnabled(NewWordPipelineStep step) =>
      enabledNewWordSteps.contains(step);

  /// Absolute stage indexes (0..4) still enabled, in pipeline order.
  List<int> get enabledNewWordStageIndexes => enabledNewWordSteps
      .map((NewWordPipelineStep s) => s.stageIndex)
      .toList(growable: false);

  WordReviewSettings copyWith({
    WordRecallStyle? recallStyle,
    bool? requireSpelling,
    int? dailyNewLimit,
    int? dailyReviewLimit,
    bool? showWordRoots,
    List<WordPracticeMode>? enabledModes,
    List<NewWordPipelineStep>? enabledNewWordSteps,
  }) {
    final List<WordPracticeMode> modes = enabledModes ?? this.enabledModes;
    final List<NewWordPipelineStep> steps =
        enabledNewWordSteps ?? this.enabledNewWordSteps;
    return WordReviewSettings(
      recallStyle: recallStyle ?? this.recallStyle,
      requireSpelling: requireSpelling ?? this.requireSpelling,
      dailyNewLimit: (dailyNewLimit ?? this.dailyNewLimit).clamp(0, 150),
      dailyReviewLimit: (dailyReviewLimit ?? this.dailyReviewLimit).clamp(
        0,
        500,
      ),
      showWordRoots: showWordRoots ?? this.showWordRoots,
      enabledModes: modes.isEmpty
          ? const <WordPracticeMode>[WordPracticeMode.recognize]
          : List<WordPracticeMode>.unmodifiable(modes),
      enabledNewWordSteps: steps.isEmpty
          ? const <NewWordPipelineStep>[NewWordPipelineStep.browse]
          : List<NewWordPipelineStep>.unmodifiable(
              NewWordPipelineStep.values.where(steps.contains),
            ),
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'recallStyle': recallStyle.name,
    'requireSpelling': requireSpelling,
    'dailyNewLimit': dailyNewLimit,
    'dailyReviewLimit': dailyReviewLimit,
    'showWordRoots': showWordRoots,
    'enabledModes': enabledModes.map((WordPracticeMode m) => m.name).toList(),
    'enabledNewWordSteps':
        enabledNewWordSteps.map((NewWordPipelineStep s) => s.name).toList(),
  };

  factory WordReviewSettings.fromJson(Map<String, dynamic> json) {
    final List<WordPracticeMode> modes = <WordPracticeMode>[];
    final Object? rawModes = json['enabledModes'];
    if (rawModes is List) {
      for (final Object? item in rawModes) {
        final WordPracticeMode? mode = WordPracticeModeX.tryParse('$item');
        if (mode != null && !modes.contains(mode)) {
          modes.add(mode);
        }
      }
    }
    final List<NewWordPipelineStep> steps = <NewWordPipelineStep>[];
    final Object? rawSteps = json['enabledNewWordSteps'];
    if (rawSteps is List) {
      for (final Object? item in rawSteps) {
        final NewWordPipelineStep? step =
            NewWordPipelineStepX.tryParse('$item');
        if (step != null && !steps.contains(step)) {
          steps.add(step);
        }
      }
    }
    return WordReviewSettings(
      recallStyle: json['recallStyle'] == WordRecallStyle.multipleChoice.name
          ? WordRecallStyle.multipleChoice
          : WordRecallStyle.flashcard,
      requireSpelling: json['requireSpelling'] == true,
      dailyNewLimit: (json['dailyNewLimit'] as num?)?.toInt() ?? 20,
      dailyReviewLimit: (json['dailyReviewLimit'] as num?)?.toInt() ?? 50,
      showWordRoots: json['showWordRoots'] as bool? ?? true,
      enabledModes: modes.isEmpty
          ? WordReviewSettings.defaults.enabledModes
          : modes,
      enabledNewWordSteps: steps.isEmpty
          ? WordReviewSettings.defaults.enabledNewWordSteps
          : steps,
    );
  }
}
