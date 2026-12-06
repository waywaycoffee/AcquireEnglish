/// Whether a subtitle / excerpt is worth an automatic companion explain.
///
/// Used before ECS `tutor/ask` so filler lines do not burn tokens or stall
/// the player. Learner-typed questions still go through even when [skip].
enum LineTeachDecision {
  /// Do not auto-call the model (Yeah / Okay / empty / noise).
  skip,

  /// Short but has a content word — prefer a light prompt if explaining.
  light,

  /// Normal auto-explain candidate.
  full,
}

/// Result of [assessLineTeachability].
class LineTeachability {
  const LineTeachability({
    required this.decision,
    required this.reason,
    this.localSkipReply = '',
  });

  final LineTeachDecision decision;
  final String reason;

  /// Shown in-sheet when we skip the network call.
  final String localSkipReply;

  bool get shouldAutoExplain =>
      decision == LineTeachDecision.full || decision == LineTeachDecision.light;

  bool get isSkip => decision == LineTeachDecision.skip;

  bool get preferLightPrompt => decision == LineTeachDecision.light;
}

/// Default copy when auto-explain is withheld.
const String kLineTeachSkipReply =
    '这句没什么好展开的，继续看就行。'
    '真有不懂的词或用法，直接问我一句就好——我不会为了讲而讲。';

/// Shorter auto-explain for [LineTeachDecision.light] lines.
const String kBanxueLightExplainPrompt =
    '当前这句较短。若几乎没有值得记的词或结构，用一两句中文说明「没什么可讲」并停。'
    '若有一个小点，只讲那一点，再给一句极短英文例句。不要堆词表，不要强行升华。';

final RegExp _tokenRe = RegExp(r"[A-Za-z]+(?:'[A-Za-z]+)?");
final RegExp _letterRe = RegExp(r'[A-Za-z]');

/// Interjections / discourse crumbs that rarely repay a full teach turn.
const Set<String> _kFillerLexemes = <String>{
  'a',
  'ah',
  'aha',
  'and',
  'aw',
  'aye',
  'bye',
  'eh',
  'er',
  'erm',
  'gee',
  'ha',
  'haha',
  'hahaha',
  'heh',
  'hello',
  'hey',
  'hi',
  'hmm',
  'hm',
  'huh',
  'i',
  'lol',
  'me',
  'mm',
  'mmm',
  'mhm',
  'nah',
  'no',
  'nope',
  'oh',
  'ok',
  'okay',
  'ooh',
  'oops',
  'ow',
  'right',
  'so',
  'sure',
  'the',
  'uh',
  'uhhuh',
  'um',
  'umm',
  'well',
  'wow',
  'ya',
  'yah',
  'yay',
  'ye',
  'yea',
  'yeah',
  'yep',
  'yes',
  'yo',
  'you',
  'yup',
};

const Set<String> _kLightKeepers = <String>{
  'please',
  'sorry',
  'thanks',
  'thank',
  'welcome',
  'excuse',
  'pardon',
  'congrats',
  'congratulations',
};

/// Assess English [excerpt] (optionally with [chinese] for empty-EN fallback).
LineTeachability assessLineTeachability(
  String excerpt, {
  String chinese = '',
}) {
  final String en = excerpt.trim();
  final String zh = chinese.trim();
  if (en.isEmpty) {
    if (zh.isEmpty) {
      return const LineTeachability(
        decision: LineTeachDecision.skip,
        reason: 'empty',
        localSkipReply: kLineTeachSkipReply,
      );
    }
    // Chinese-only cue: still skip auto-teach (companion needs EN anchor).
    return const LineTeachability(
      decision: LineTeachDecision.skip,
      reason: 'no_english',
      localSkipReply: '这句没有英文字幕，我没法对着原文讲。'
          '换到有英文的一句，或把英文打给我。',
    );
  }

  if (!_letterRe.hasMatch(en)) {
    return const LineTeachability(
      decision: LineTeachDecision.skip,
      reason: 'non_latin',
      localSkipReply: kLineTeachSkipReply,
    );
  }

  final List<String> tokens = _tokenRe
      .allMatches(en)
      .map((Match m) => m.group(0)!.toLowerCase())
      .toList(growable: false);

  if (tokens.isEmpty) {
    return const LineTeachability(
      decision: LineTeachDecision.skip,
      reason: 'no_tokens',
      localSkipReply: kLineTeachSkipReply,
    );
  }

  final List<String> content = tokens
      .where((String t) => !_kFillerLexemes.contains(t))
      .toList(growable: false);

  if (content.isEmpty) {
    return const LineTeachability(
      decision: LineTeachDecision.skip,
      reason: 'filler_only',
      localSkipReply: kLineTeachSkipReply,
    );
  }

  // Single content word that is still a social crumb.
  if (content.length == 1 && _kLightKeepers.contains(content.first)) {
    return const LineTeachability(
      decision: LineTeachDecision.light,
      reason: 'polite_crumb',
    );
  }

  if (content.length == 1 && tokens.length <= 2) {
    // "Really?" / "Perfect." — usually not worth a full 讲解 turn.
    return const LineTeachability(
      decision: LineTeachDecision.skip,
      reason: 'single_crumb',
      localSkipReply: kLineTeachSkipReply,
    );
  }

  if (tokens.length <= 3 && content.length <= 2 && en.length <= 18) {
    return const LineTeachability(
      decision: LineTeachDecision.light,
      reason: 'short_content',
    );
  }

  if (tokens.length <= 4 && content.length <= 2) {
    return const LineTeachability(
      decision: LineTeachDecision.light,
      reason: 'compact',
    );
  }

  return const LineTeachability(
    decision: LineTeachDecision.full,
    reason: 'teachable',
  );
}
