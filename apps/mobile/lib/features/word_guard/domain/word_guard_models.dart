/// One lemma in a Word Guard Forest run (placeholder art; no third-party IP).
class WordGuardCard {
  const WordGuardCard({
    required this.lemma,
    this.gloss = '',
    this.audioUrl = '',
    this.source = '词书',
    this.example = '',
    this.reviewKey = '',
  });

  final String lemma;
  final String gloss;
  final String audioUrl;
  final String source;
  final String example;
  final String reviewKey;
}

/// End-of-run summary passed to the result screen.
class WordGuardResult {
  const WordGuardResult({
    required this.total,
    required this.correctCount,
    required this.wrongWords,
    required this.barrierHp,
    required this.barrierMax,
    required this.cleared,
    this.bookTitle = '',
    this.queued = 0,
    this.stars = 0,
    this.skipped = 0,
  });

  final int total;
  final int correctCount;
  final List<WordGuardCard> wrongWords;
  final int barrierHp;
  final int barrierMax;
  final bool cleared;
  final String bookTitle;
  final int queued;
  final int stars;
  final int skipped;

  int get newlyMastered =>
      (correctCount - wrongWords.length).clamp(0, correctCount);
}
