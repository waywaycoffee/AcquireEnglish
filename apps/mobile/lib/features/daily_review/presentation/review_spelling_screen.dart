import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:fsrs/fsrs.dart' as fsrs;

import '../../shared/presentation/pad/app_design_tokens.dart';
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

/// Formal spelling gate used as a WordPracticeMode.spell stage.
///
/// Letters are typed into inline blanks on the word itself (no separate
/// answer line). Illustration + clip strip are always present.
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

  /// Speak a phonics segment / guide step (自然拼读).
  final Future<void> Function(String text)? onSpeakSegment;

  final bool fillMissingLetters;

  /// Word Atlas / syllabus illustration (plate shown when empty).
  final String imageUrl;

  /// Optional meta under the video strip (course · episode).
  final String clipLabel;

  /// Optional English line shown on the video strip.
  final String clipSentence;

  /// Show natural-phonics coach above the spelling blanks.
  final bool showPhonics;

  @override
  State<ReviewSpellingScreen> createState() => _ReviewSpellingScreenState();
}

class _ReviewSpellingScreenState extends State<ReviewSpellingScreen> {
  final TextEditingController _input = TextEditingController();
  final FocusNode _focus = FocusNode();
  bool _incorrect = false;
  bool _hadMistake = false;
  bool _checking = false;
  int _attempts = 0;
  late final List<int> _blankIndexes = _selectBlankIndexes();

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

  int get _maxInputLen => _blankIndexes.length;

  String get _typed => _input.text.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');

  @override
  void initState() {
    super.initState();
    _input.addListener(_onTyped);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _input.removeListener(_onTyped);
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onTyped() {
    final String raw = _input.text;
    final String cleaned =
        raw.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
    final String clipped =
        cleaned.length > _maxInputLen ? cleaned.substring(0, _maxInputLen) : cleaned;
    if (clipped != raw) {
      _input.value = TextEditingValue(
        text: clipped,
        selection: TextSelection.collapsed(offset: clipped.length),
      );
      return;
    }
    if (_incorrect) {
      setState(() => _incorrect = false);
    } else {
      setState(() {});
    }
    if (clipped.length == _maxInputLen) {
      // Soft auto-check once the blanks are full.
      Future<void>.delayed(const Duration(milliseconds: 180), () {
        if (!mounted) return;
        if (_typed.length == _maxInputLen) _check();
      });
    }
  }

  void _check() {
    if (_checking) return;
    _checking = true;
    String normalize(String value) =>
        value.trim().toLowerCase().replaceAll('’', "'");
    final String expected = _blankIndexes.map((int i) => widget.word[i]).join();
    final bool ok = normalize(_typed) == normalize(expected);
    if (ok) {
      Navigator.of(context).pop(
        SpellStageResult(
          rating: ratingFromSpellResult(correct: true, hadMistake: _hadMistake),
          hadMistake: _hadMistake,
        ),
      );
      return;
    }
    _attempts += 1;
    setState(() {
      _incorrect = true;
      _hadMistake = true;
      _checking = false;
    });
    if (_attempts >= 3) {
      Navigator.of(context).pop(
        const SpellStageResult(rating: fsrs.Rating.again, hadMistake: true),
      );
    }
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
      out.add(
        _LetterSlot(
          char: has ? typed[cursor] : '',
          filled: has,
          locked: false,
          active: cursor == typed.length,
          incorrect: _incorrect,
        ),
      );
      cursor += 1;
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final bool listen = widget.prompt == SpellPromptKind.listen;
    final String typed = _typed;

    return Scaffold(
      backgroundColor: AppDesignTokens.softWhite,
      appBar: AppBar(
        backgroundColor: AppDesignTokens.softWhite,
        foregroundColor: AppDesignTokens.textPrimary,
        title: Text(
          listen ? '听写拼写' : '拼 · 填空拼写',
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
                  onSpeak: widget.onSpeakSegment ??
                      (String text) async {
                        widget.onListen?.call();
                      },
                ),
              ],
              const SizedBox(height: 18),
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
              if (listen) ...<Widget>[
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.tonalIcon(
                    onPressed: widget.onListen,
                    icon: const Icon(Icons.volume_up_rounded),
                    label: const Text('播放发音'),
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Text(
                '键盘输入会直接写入下方横线',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppDesignTokens.textSecondary,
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
              if (_incorrect) ...<Widget>[
                const SizedBox(height: 14),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: AppDesignTokens.dangerSoft,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppDesignTokens.dangerText.withValues(alpha: 0.55),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    child: Text(
                      _attempts >= 2
                          ? '再试一次，错满 3 次本关记为忘记'
                          : '拼写有误，点横线继续改',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: AppDesignTokens.dangerText,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 22),
              FilledButton(
                onPressed: _check,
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
                onPressed: _giveUp,
                child: Text(
                  '不会拼，跳过',
                  style: TextStyle(color: AppDesignTokens.textSecondary),
                ),
              ),
            ],
          ),
          // Invisible field captures the soft keyboard; glyphs render in slots.
          Opacity(
            opacity: 0.01,
            child: SizedBox(
              height: 1,
              child: TextField(
                controller: _input,
                focusNode: _focus,
                autofocus: true,
                autocorrect: false,
                enableSuggestions: false,
                keyboardType: TextInputType.visiblePassword,
                textCapitalization: TextCapitalization.none,
                inputFormatters: <TextInputFormatter>[
                  FilteringTextInputFormatter.allow(RegExp('[A-Za-z]')),
                  LengthLimitingTextInputFormatter(_maxInputLen),
                ],
                spellCheckConfiguration: const SpellCheckConfiguration.disabled(),
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _check(),
              ),
            ),
          ),
        ],
      ),
    );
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
