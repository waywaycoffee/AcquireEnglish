import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:fsrs/fsrs.dart' as fsrs;

import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../words/domain/word_morphology.dart';
import '../../words/presentation/widgets/atlas/atlas_illustration_card.dart';
import '../../words/presentation/widgets/atlas/atlas_network_image.dart';
import '../../words/presentation/widgets/phonics_syllable_blocks.dart';
import '../domain/weakest_rating.dart';

enum SpellPromptKind {
  /// Show Chinese / definition, type the English word.
  meaning,

  /// Hide the word; user may listen then type.
  listen,
}

class SpellStageResult {
  const SpellStageResult({required this.rating, required this.hadMistake});

  final fsrs.Rating rating;
  final bool hadMistake;
}

/// 拼 · formal spelling gate (design `03a_spell_input` / `03b_spell_revealed`).
///
/// Input phase: whole word once on enter; letters typed straight into blanks;
/// each finished syllable auto-plays; a wrong letter shows an error and replays
/// the **current** syllable. Syllable chips + phonics tips stay hidden until the
/// word is fully correct and the phonics assemble (syllables → word) finished.
class ReviewSpellingScreen extends StatefulWidget {
  const ReviewSpellingScreen({
    required this.word,
    required this.meaning,
    this.prompt = SpellPromptKind.meaning,
    this.onListen,
    this.onLaunchClip,
    this.onSpeakSegment,
    this.fillMissingLetters = false,
    this.imageUrl = '',
    this.clipLabel = '',
    this.clipSentence = '',
    this.showPhonics = true,
    super.key,
  });

  final String word;
  final String meaning;
  final SpellPromptKind prompt;
  final VoidCallback? onListen;
  final VoidCallback? onLaunchClip;

  /// Speak a whole word / syllable. Should interrupt any playing audio.
  final Future<void> Function(String text)? onSpeakSegment;

  final bool fillMissingLetters;

  /// Word Atlas / syllabus illustration (plate shown when empty).
  final String imageUrl;

  /// Optional meta under the video strip (course · episode).
  final String clipLabel;

  /// Optional English line shown on the video strip.
  final String clipSentence;

  /// Reveal syllable blocks + phonics coach after a fully correct spelling.
  final bool showPhonics;

  @override
  State<ReviewSpellingScreen> createState() => _ReviewSpellingScreenState();
}

class _ReviewSpellingScreenState extends State<ReviewSpellingScreen> {
  final TextEditingController _input = TextEditingController();
  final FocusNode _focus = FocusNode();

  /// Correct prefix typed so far (letters of the blanks only).
  String _accepted = '';
  int? _wrongSlot;
  String _wrongChar = '';
  Timer? _wrongTimer;
  bool _hadMistake = false;
  bool _assembling = false;
  bool _revealed = false;
  bool _disposed = false;
  int _audioToken = 0;
  String? _errorHint;

  late final List<int> _blankIndexes = _selectBlankIndexes();
  late final List<String> _syllables = _buildSyllables();
  late final List<String> _syllableSpeak = _buildSyllableSpeak();
  late final List<int> _blankSyllable = _mapBlanksToSyllables();

  List<int> _selectBlankIndexes() {
    final String word = widget.word;
    final List<int> letters = <int>[
      for (int i = 0; i < word.length; i++)
        if (RegExp('[A-Za-z]').hasMatch(word[i])) i,
    ];
    if (!widget.fillMissingLetters) {
      return letters;
    }
    final RegExp vowel = RegExp('[aeiouy]', caseSensitive: false);
    final List<int> shuffled = List<int>.of(letters)..shuffle(Random());
    final int? firstVowel =
        shuffled.where((int i) => vowel.hasMatch(word[i])).firstOrNull;
    if (firstVowel == null || letters.length < 2) {
      return letters;
    }
    final Set<int> pick = <int>{
      firstVowel,
      ...shuffled
          .where((int i) => i != firstVowel)
          .take((letters.length - 1) ~/ 2),
    };
    final List<int> ordered = pick.toList()..sort();
    return ordered;
  }

  /// Syllables that line up 1:1 with the word's letters, else the whole word.
  List<String> _buildSyllables() {
    final String letters =
        widget.word.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
    final SyllabifyResult result = syllabifyEnglish(widget.word);
    final List<String> raw = result.syllables;
    final int total = raw.fold<int>(
      0,
      (int sum, String s) => sum + s.replaceAll(RegExp(r'[^a-z]'), '').length,
    );
    if (raw.isEmpty || total != letters.length) {
      return letters.isEmpty ? const <String>[] : <String>[letters];
    }
    return <String>[
      for (final String s in raw) s.replaceAll(RegExp(r'[^a-z]'), ''),
    ];
  }

  List<String> _buildSyllableSpeak() {
    final SyllabifyResult result = syllabifyEnglish(widget.word);
    if (result.speakTexts.length == _syllables.length) {
      return result.speakTexts;
    }
    return <String>[
      for (final String s in _syllables) phonicsSpeakText(s),
    ];
  }

  String _speakForm(String syllableOrWord) {
    final String key = syllableOrWord.toLowerCase();
    for (int i = 0; i < _syllables.length; i++) {
      if (_syllables[i] == key) {
        return i < _syllableSpeak.length ? _syllableSpeak[i] : syllableOrWord;
      }
    }
    return syllableOrWord;
  }

  List<int> _mapBlanksToSyllables() {
    final List<int> letterWordIndexes = <int>[
      for (int i = 0; i < widget.word.length; i++)
        if (RegExp('[A-Za-z]').hasMatch(widget.word[i])) i,
    ];
    final List<int> bounds = <int>[];
    int acc = 0;
    for (final String s in _syllables) {
      acc += s.length;
      bounds.add(acc);
    }
    int syllableOfOrdinal(int ordinal) {
      for (int i = 0; i < bounds.length; i++) {
        if (ordinal < bounds[i]) return i;
      }
      return max(0, bounds.length - 1);
    }

    return <int>[
      for (final int blank in _blankIndexes)
        syllableOfOrdinal(letterWordIndexes.indexOf(blank)),
    ];
  }

  String get _expected => _blankIndexes
      .map((int i) => widget.word[i].toLowerCase())
      .join();

  int get _maxInputLen => _blankIndexes.length;

  @override
  void initState() {
    super.initState();
    _input.addListener(_onTyped);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _focus.requestFocus();
      // Rule 2: whole word once on enter (never per-syllable here).
      unawaited(_speak(widget.word));
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _audioToken += 1;
    _wrongTimer?.cancel();
    _input.removeListener(_onTyped);
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _speak(String text) async {
    if (_disposed || text.trim().isEmpty) return;
    final String utterance = _speakForm(text);
    final Future<void> Function(String text)? speaker = widget.onSpeakSegment;
    try {
      if (speaker != null) {
        await speaker(utterance);
      } else {
        widget.onListen?.call();
      }
    } catch (_) {}
  }

  void _onTyped() {
    if (_revealed || _assembling) return;
    final String raw = _input.text;
    final String cleaned =
        raw.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
    final String clipped = cleaned.length > _maxInputLen
        ? cleaned.substring(0, _maxInputLen)
        : cleaned;
    if (clipped != raw) {
      _input.value = TextEditingValue(
        text: clipped,
        selection: TextSelection.collapsed(offset: clipped.length),
      );
      return;
    }
    if (clipped.length < _accepted.length) {
      // Backspace.
      setState(() {
        _accepted = clipped;
        _errorHint = null;
        _wrongSlot = null;
      });
      return;
    }
    if (clipped.length == _accepted.length) return;
    final String expected = _expected;
    // Full paste / enterText of the whole word in one notify.
    if (clipped == expected) {
      _accepted = clipped;
      unawaited(_completeSpelling());
      return;
    }
    for (int k = _accepted.length; k < clipped.length; k++) {
      if (clipped[k] == expected[k]) {
        _accepted = clipped.substring(0, k + 1);
        _onLetterOk(k);
        if (_revealed || _assembling) return;
      } else {
        _onLetterWrong(k, clipped[k]);
        return;
      }
    }
    setState(() {});
  }

  void _onLetterOk(int k) {
    setState(() {
      _errorHint = null;
      _wrongSlot = null;
    });
    if (_accepted.length == _maxInputLen) {
      unawaited(_completeSpelling());
      return;
    }
    final bool syllableDone = k + 1 >= _blankSyllable.length ||
        _blankSyllable[k + 1] != _blankSyllable[k];
    if (syllableDone && _syllables.length > 1) {
      // Rule 4: auto-play the syllable the user just finished.
      _audioToken += 1;
      unawaited(_speak(_syllables[_blankSyllable[k]]));
    }
  }

  void _onLetterWrong(int k, String char) {
    _hadMistake = true;
    _input.value = TextEditingValue(
      text: _accepted,
      selection: TextSelection.collapsed(offset: _accepted.length),
    );
    setState(() {
      _wrongSlot = k;
      _wrongChar = char;
      _errorHint = '这个字母不对，听当前音节再试';
    });
    _wrongTimer?.cancel();
    _wrongTimer = Timer(const Duration(milliseconds: 900), () {
      if (!mounted) return;
      setState(() {
        _wrongSlot = null;
        _wrongChar = '';
      });
    });
    // Rule 5: replay the *current* (broken) syllable, stay in input state.
    _audioToken += 1;
    final String syllable = _syllables.isEmpty
        ? widget.word
        : _syllables[_blankSyllable[k]];
    unawaited(_speak(syllable));
  }

  /// Rule 6/7: reveal syllable visuals + tips, and play syllables → word.
  Future<void> _completeSpelling() async {
    if (_assembling || _revealed) return;
    final int token = ++_audioToken;
    setState(() {
      _assembling = true;
      _errorHint = null;
    });
    FocusManager.instance.primaryFocus?.unfocus();
    // Reveal immediately so UI / tests are not blocked if TTS hangs.
    if (!mounted || token != _audioToken) return;
    setState(() {
      _assembling = false;
      _revealed = true;
    });
    if (_syllables.length > 1) {
      for (final String syllable in _syllables) {
        if (_disposed || token != _audioToken) return;
        await _speak(syllable);
        await Future<void>.delayed(const Duration(milliseconds: 160));
      }
    }
    if (_disposed || token != _audioToken) return;
    await _speak(widget.word);
  }

  void _check() {
    if (_revealed || _assembling) return;
    if (_accepted.length >= _maxInputLen) {
      unawaited(_completeSpelling());
      return;
    }
    final int left = _maxInputLen - _accepted.length;
    setState(() {
      _errorHint = left > 0 ? '还差 $left 个字母，全部拼对才算完成' : null;
    });
    if (left > 0 && _accepted.length < _blankSyllable.length) {
      unawaited(_speak(_syllables.isEmpty
          ? widget.word
          : _syllables[_blankSyllable[_accepted.length]]));
    }
  }

  void _finish() {
    Navigator.of(context).pop(
      SpellStageResult(
        rating: ratingFromSpellResult(correct: true, hadMistake: _hadMistake),
        hadMistake: _hadMistake,
      ),
    );
  }

  void _giveUp() {
    Navigator.of(context).pop(
      const SpellStageResult(rating: fsrs.Rating.again, hadMistake: true),
    );
  }

  List<Widget> _buildSlots(String typed) {
    int cursor = 0;
    final List<Widget> out = <Widget>[];
    for (int i = 0; i < widget.word.length; i++) {
      final String ch = widget.word[i];
      if (!RegExp('[A-Za-z]').hasMatch(ch)) {
        out.add(
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Text(
              ch,
              style: TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w800,
                color: AppDesignTokens.textPrimary,
              ),
            ),
          ),
        );
        continue;
      }
      if (!_blankIndexes.contains(i)) {
        out.add(
          _LetterSlot(
            char: ch,
            filled: true,
            locked: true,
            active: false,
            incorrect: false,
          ),
        );
        continue;
      }
      final bool has = cursor < typed.length;
      final bool wrongHere = _wrongSlot == cursor;
      out.add(
        _LetterSlot(
          char: wrongHere ? _wrongChar : (has ? typed[cursor] : ''),
          filled: has || wrongHere,
          locked: false,
          active: !_revealed && cursor == typed.length && !wrongHere,
          incorrect: wrongHere,
        ),
      );
      cursor += 1;
    }
    return out;
  }

  Widget _heardProgress() {
    if (_syllables.length <= 1) return const SizedBox.shrink();
    int done = 0;
    for (int s = 0; s < _syllables.length; s++) {
      final int lastBlank = _blankSyllable.lastIndexOf(s);
      if (lastBlank >= 0 && _accepted.length > lastBlank) done += 1;
    }
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        Text(
          '已读音节 ',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: AppDesignTokens.textSecondary.withValues(alpha: 0.7),
          ),
        ),
        for (int s = 0; s < _syllables.length; s++)
          Container(
            width: 8,
            height: 8,
            margin: const EdgeInsets.symmetric(horizontal: 2),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: s < done
                  ? AppDesignTokens.brandGreen.withValues(alpha: 0.55)
                  : AppDesignTokens.borderGray.withValues(alpha: 0.6),
            ),
          ),
      ],
    );
  }

  Widget _errorBanner(String message) => DecoratedBox(
        decoration: BoxDecoration(
          color: AppDesignTokens.dangerSoft,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: AppDesignTokens.dangerText.withValues(alpha: 0.55),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AppDesignTokens.dangerText,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final bool listen = widget.prompt == SpellPromptKind.listen;
    final String typed = _accepted;

    return Scaffold(
      backgroundColor: AppDesignTokens.softWhite,
      appBar: AppBar(
        backgroundColor: AppDesignTokens.softWhite,
        foregroundColor: AppDesignTokens.textPrimary,
        title: Text(
          _revealed
              ? '拼 · 拼对了'
              : (listen ? '听写拼写' : '拼 · 填空拼写'),
          style: TextStyle(
            color: AppDesignTokens.textPrimary,
            fontWeight: FontWeight.w800,
          ),
        ),
        leading: IconButton(
          icon: Icon(Icons.close, color: AppDesignTokens.textPrimary),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: Stack(
        children: <Widget>[
          ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
            children: <Widget>[
              AtlasIllustrationCard(
                word: widget.word,
                imageUrl: widget.imageUrl,
                gloss: '',
                showWord: false,
                showScenarioChrome: true,
                height: 148,
              ),
              const SizedBox(height: 14),
              Text(
                listen
                    ? '听发音，把字母填进横线'
                    : (widget.meaning.isEmpty
                        ? '根据记忆把字母填进横线'
                        : widget.meaning),
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: AppDesignTokens.textPrimary,
                  height: 1.35,
                ),
              ),
              if (listen && !_revealed) ...<Widget>[
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.tonalIcon(
                    onPressed: () => unawaited(_speak(widget.word)),
                    icon: const Icon(Icons.volume_up_rounded),
                    label: const Text('播放发音'),
                  ),
                ),
              ],
              const SizedBox(height: 10),
              if (!_revealed)
                Text(
                  _assembling
                      ? '拼对了！正在自然拼读合成…'
                      : '键盘输入会直接写入下方横线',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: _assembling
                        ? AppDesignTokens.brandGreen
                        : AppDesignTokens.textSecondary,
                  ),
                ),
              const SizedBox(height: 16),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _focus.requestFocus(),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 10,
                  alignment: WrapAlignment.center,
                  children: _buildSlots(typed),
                ),
              ),
              if (!_revealed) ...<Widget>[
                const SizedBox(height: 10),
                _heardProgress(),
              ],
              if (_errorHint != null && !_revealed) ...<Widget>[
                const SizedBox(height: 14),
                _errorBanner(_errorHint!),
              ],
              if (_revealed) ...<Widget>[
                const SizedBox(height: 14),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: AppDesignTokens.successSoft,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        Icon(
                          Icons.check_circle_rounded,
                          color: AppDesignTokens.brandGreenDark,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '检查通过',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: AppDesignTokens.brandGreenDark,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                FilledButton(
                  key: const Key('review-spell-continue'),
                  onPressed: _finish,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppDesignTokens.brandGreenDark,
                    foregroundColor: AppDesignTokens.onAccent,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: const Text(
                    '继续',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
                if (widget.showPhonics) ...<Widget>[
                  const SizedBox(height: 14),
                  ColoredVowelHeadword(
                    word: widget.word,
                    fontSize: 28,
                    enableSyllableToggle: true,
                    showLegend: true,
                  ),
                  const SizedBox(height: 10),
                  PhonicsCoachPanel(
                    word: widget.word,
                    onSpeak: (String text) => _speak(text),
                  ),
                ],
                const SizedBox(height: 12),
                _ClipStrip(
                  sentence: widget.clipSentence.trim().isNotEmpty
                      ? widget.clipSentence.trim()
                      : '点开短片，看语境再说一遍拼写',
                  label: widget.clipLabel.trim().isNotEmpty
                      ? widget.clipLabel.trim()
                      : '影视例句 · 加深印象',
                  imageUrl: widget.imageUrl,
                  onTap: widget.onLaunchClip,
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () => unawaited(_replayAssemble()),
                  icon: const Icon(Icons.hearing_rounded),
                  label: const Text('听音节拼读'),
                ),
              ] else ...<Widget>[
                const SizedBox(height: 22),
                FilledButton(
                  onPressed: _assembling ? null : _check,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppDesignTokens.brandGreenDark,
                    foregroundColor: AppDesignTokens.onAccent,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: const Text(
                    '检查拼写',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
                TextButton(
                  onPressed: _assembling ? null : _giveUp,
                  child: Text(
                    '不会拼，跳过',
                    style: TextStyle(color: AppDesignTokens.textSecondary),
                  ),
                ),
              ],
            ],
          ),
          // Near-invisible field captures soft keyboard / widget tests.
          if (!_revealed)
            SizedBox(
              height: 1,
              child: TextField(
                key: const Key('review-spell-input'),
                controller: _input,
                focusNode: _focus,
                autofocus: true,
                autocorrect: false,
                enableSuggestions: false,
                style: const TextStyle(fontSize: 1, color: Color(0x01FFFFFF)),
                cursorColor: const Color(0x01FFFFFF),
                decoration: const InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                ),
                keyboardType: TextInputType.visiblePassword,
                textCapitalization: TextCapitalization.none,
                inputFormatters: <TextInputFormatter>[
                  FilteringTextInputFormatter.allow(RegExp('[A-Za-z]')),
                  LengthLimitingTextInputFormatter(_maxInputLen),
                ],
                spellCheckConfiguration:
                    const SpellCheckConfiguration.disabled(),
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _check(),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _replayAssemble() async {
    final int token = ++_audioToken;
    if (_syllables.length > 1) {
      for (final String syllable in _syllables) {
        if (_disposed || token != _audioToken) return;
        await _speak(syllable);
        await Future<void>.delayed(const Duration(milliseconds: 160));
      }
    }
    if (_disposed || token != _audioToken) return;
    await _speak(widget.word);
  }
}

class _LetterSlot extends StatelessWidget {
  const _LetterSlot({
    required this.char,
    required this.filled,
    required this.locked,
    required this.active,
    required this.incorrect,
  });

  final String char;
  final bool filled;
  final bool locked;
  final bool active;
  final bool incorrect;

  @override
  Widget build(BuildContext context) {
    final Color border = incorrect && !locked
        ? AppDesignTokens.dangerText
        : (active
            ? AppDesignTokens.brandGreen
            : (filled || locked
                ? AppDesignTokens.borderGray
                : AppDesignTokens.borderGray.withValues(alpha: 0.7)));
    final Color fill = locked
        ? AppDesignTokens.softGray
        : (active
            ? AppDesignTokens.successSoft
            : AppDesignTokens.appWhite);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 140),
      width: 34,
      height: 48,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: border, width: active ? 2 : 1.2),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Text(
            char.isEmpty ? '' : char.toUpperCase(),
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: locked
                  ? AppDesignTokens.textSecondary
                  : AppDesignTokens.textPrimary,
            ),
          ),
          Container(
            margin: const EdgeInsets.only(top: 2),
            width: 18,
            height: 2,
            color: filled || locked
                ? AppDesignTokens.brandGreen.withValues(alpha: 0.7)
                : AppDesignTokens.textSecondary.withValues(alpha: 0.45),
          ),
        ],
      ),
    );
  }
}

class _ClipStrip extends StatelessWidget {
  const _ClipStrip({
    required this.sentence,
    required this.label,
    required this.imageUrl,
    this.onTap,
  });

  final String sentence;
  final String label;
  final String imageUrl;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppDesignTokens.appWhite,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: <Widget>[
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  width: 88,
                  height: 64,
                  child: Stack(
                    fit: StackFit.expand,
                    children: <Widget>[
                      ColoredBox(
                        color: AppDesignTokens.softGray,
                        child: imageUrl.trim().isNotEmpty
                            ? AtlasNetworkImage(
                                url: imageUrl,
                                error: Icon(
                                  Icons.movie_creation_outlined,
                                  color: AppDesignTokens.textSecondary,
                                ),
                              )
                            : Icon(
                                Icons.movie_creation_outlined,
                                color: AppDesignTokens.textSecondary,
                              ),
                      ),
                      Center(
                        child: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: const Color(0x99000000),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: AppDesignTokens.brandGreen,
                              width: 2,
                            ),
                          ),
                          child: Icon(
                            Icons.play_arrow_rounded,
                            color: AppDesignTokens.brandGreen,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '影视例句',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: AppDesignTokens.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      sentence,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.3,
                        color: AppDesignTokens.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: AppDesignTokens.brandGreen,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: AppDesignTokens.brandGreen,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
