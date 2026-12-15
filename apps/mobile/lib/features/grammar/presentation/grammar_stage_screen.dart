import 'dart:math' as math;

import '../../ai_tutor/presentation/page_companion.dart';
import 'package:flutter/material.dart';

import '../domain/grammar_graph.dart';
import 'grammar_theme.dart';

/// 语法「剧场闯关」：把一章的小节排成一幕幕，台词里留空，答对才能推进剧情。
///
/// 和单词小剧场（`word-story.html`）同一套观感：两位角色在舞台上对话，
/// 说话的一方高亮、另一方压暗，台词中留空，选词正确后角色点头、糖果 +N，
/// 剧情继续；答错扣一颗心，心掉光就重来本幕。
///
/// 和普通练习的区别在“闯关”这层：有血条、连击、幕进度、首领幕、星级结算
/// 和错句回顾，不是做完一题跳到下一题的清单感。
class GrammarStageScreen extends StatefulWidget {
  const GrammarStageScreen({
    super.key,
    required this.chapterTitle,
    required this.chapterNumber,
    required this.sections,
  });

  final String chapterTitle;
  final int chapterNumber;
  final List<GrammarGraphNode> sections;

  @override
  State<GrammarStageScreen> createState() => _GrammarStageScreenState();
}

class _GrammarStageScreenState extends State<GrammarStageScreen> implements CompanionSource {
  @override
  Future<CompanionPassage> prepareCompanion() async {
    if (_acts.isEmpty || _finished || _showIntro) {
      return CompanionPassage('语法闯关', widget.chapterTitle);
    }
    return CompanionPassage(widget.chapterTitle,
        [_beat.english, _beat.chinese, ..._beat.options].join('\n'));
  }

  late final List<_Act> _acts = _buildActs();

  int _actIndex = 0;
  int _beatIndex = 0;
  int _hearts = 3;
  int _candy = 0;
  int _combo = 0;
  int _bestCombo = 0;
  int _correct = 0;
  int _totalAnswered = 0;
  final List<_MissedBeat> _missed = <_MissedBeat>[];

  /// 当前题选错的选项，用于标红；选对后清空。
  String? _wrongPick;
  bool _locked = false;
  bool _finished = false;
  bool _showIntro = true;

  static const List<_Actor> _cast = <_Actor>[
    _Actor('栗栗鼠', 'assets/word_guard/pet_hamster_portrait_1024.webp'),
    _Actor('雪铃猫', 'assets/word_guard/pet_cat_snow_portrait_1024.webp'),
    _Actor('焰尾兽', 'assets/word_guard/pet_ember_portrait_1024.webp'),
    _Actor('苔石守卫', 'assets/word_guard/boss_tree_forget_portrait_1024.webp'),
  ];

  _Act get _act => _acts[_actIndex];
  _Beat get _beat => _act.beats[_beatIndex];
  bool get _isBossAct => _actIndex == _acts.length - 1;

  List<_Act> _buildActs() {
    final List<GrammarGraphNode> sections = widget.sections;
    final List<_Act> acts = <_Act>[];
    int actNo = 0;
    for (final GrammarGraphNode section in sections) {
      actNo++;
      final List<String> defs = _splitSentences(section.definitionZh);
      final List<GrammarExample> examples = section.examples
          .where((GrammarExample e) => e.sentenceEn.trim().isNotEmpty)
          .take(3)
          .toList();

      final List<_Beat> beats = <_Beat>[];
      if (defs.isNotEmpty) {
        beats.add(
          _Beat(
            speaker: 0,
            english: '',
            chinese: defs.first,
            narration: true,
          ),
        );
      }
      for (int i = 0; i < examples.length; i++) {
        final GrammarExample ex = examples[i];
        final _Cloze? cloze = _makeCloze(
          ex.sentenceEn,
          seed: actNo * 10 + i,
          pool: _wordPool(sections),
        );
        beats.add(
          _Beat(
            speaker: i.isEven ? 1 : 0,
            english: cloze?.blanked ?? ex.sentenceEn,
            chinese: ex.sentenceZh,
            answer: cloze?.answer,
            options: cloze?.options ?? const <String>[],
            hint: section.titleZh,
          ),
        );
      }
      if (beats.isEmpty) {
        beats.add(
          _Beat(
            speaker: 0,
            english: '',
            chinese: '这一幕还没有例证，先用这一节的标题回忆一遍用法。',
            narration: true,
          ),
        );
      }
      acts.add(_Act(title: section.titleZh, beats: beats));
    }
    return acts;
  }

  static List<String> _wordPool(List<GrammarGraphNode> sections) {
    final List<String> pool = <String>[];
    for (final GrammarGraphNode s in sections) {
      for (final GrammarExample e in s.examples) {
        pool.addAll(
          e.sentenceEn
              .split(RegExp(r'[^A-Za-z\-]+'))
              .where((String w) => w.length >= 4),
        );
      }
    }
    return pool;
  }

  static List<String> _splitSentences(String raw) => raw
      .split(RegExp(r'(?<=[。；！？])'))
      .map((String s) => s.trim())
      .where((String s) => s.isNotEmpty)
      .toList();

  _Cloze? _makeCloze(
    String sentence, {
    required int seed,
    required List<String> pool,
  }) {
    final RegExp wordRe = RegExp(r"[A-Za-z][A-Za-z'\-]*");
    final List<RegExpMatch> matches = wordRe.allMatches(sentence).toList();
    final List<RegExpMatch> candidates = matches
        .where((RegExpMatch m) => m.group(0)!.length >= 4)
        .toList();
    if (candidates.isEmpty) return null;
    final math.Random rnd = math.Random(seed);
    final RegExpMatch pick = candidates[rnd.nextInt(candidates.length)];
    final String answer = pick.group(0)!;
    final String blanked =
        '${sentence.substring(0, pick.start)}____${sentence.substring(pick.end)}';

    final Set<String> distractors = <String>{};
    final List<String> shuffled = List<String>.from(pool)..shuffle(rnd);
    for (final String w in shuffled) {
      final String lower = w.toLowerCase();
      if (lower == answer.toLowerCase()) continue;
      if (lower.length < 3) continue;
      if (lower.length > answer.length + 4) continue;
      distractors.add(w);
      if (distractors.length >= 2) break;
    }
    final List<String> options = <String>[answer, ...distractors]..shuffle(rnd);
    return _Cloze(blanked: blanked, answer: answer, options: options);
  }

  void _advance() {
    final _Act act = _act;
    if (_beatIndex + 1 < act.beats.length) {
      setState(() {
        _beatIndex++;
        _wrongPick = null;
        _locked = false;
      });
      return;
    }
    if (_actIndex + 1 < _acts.length) {
      setState(() {
        _actIndex++;
        _beatIndex = 0;
        _hearts = _isBossAct ? 5 : 3;
        _wrongPick = null;
        _locked = false;
      });
      return;
    }
    setState(() => _finished = true);
  }

  void _answer(String pick) {
    final _Beat beat = _beat;
    if (_locked || beat.answer == null) return;
    _totalAnswered++;
    if (pick == beat.answer) {
      setState(() {
        _locked = true;
        _correct++;
        _combo++;
        _bestCombo = math.max(_bestCombo, _combo);
        _candy += 10 + math.min(_combo, 5) * 2;
        _wrongPick = null;
      });
      Future<void>.delayed(
        const Duration(milliseconds: 620),
        () {
          if (mounted) _advance();
        },
      );
      return;
    }

    setState(() {
      _hearts--;
      _combo = 0;
      _wrongPick = pick;
    });
    _missed.add(
      _MissedBeat(
        english: beat.english.replaceAll('____', beat.answer ?? '____'),
        chinese: beat.chinese,
        hint: beat.hint,
      ),
    );
    if (_hearts <= 0) {
      Future<void>.delayed(const Duration(milliseconds: 700), () {
        if (!mounted) return;
        _restartAct();
      });
    }
  }

  void _restartAct() {
    setState(() {
      _hearts = _isBossAct ? 5 : 3;
      _combo = 0;
      _beatIndex = 0;
      _wrongPick = null;
      _locked = false;
    });
  }

  void _restartAll() {
    setState(() {
      _actIndex = 0;
      _beatIndex = 0;
      _hearts = 3;
      _candy = 0;
      _combo = 0;
      _bestCombo = 0;
      _correct = 0;
      _totalAnswered = 0;
      _missed.clear();
      _wrongPick = null;
      _locked = false;
      _finished = false;
      _showIntro = false;
    });
  }

  int get _stars {
    if (_totalAnswered == 0) return 1;
    final double acc = _correct / _totalAnswered;
    if (acc >= 0.95) return 3;
    if (acc >= 0.75) return 2;
    return 1;
  }

  @override
  Widget build(BuildContext context) {
    if (_finished) return _buildResult();
    if (_showIntro) return _buildIntro();

    final _Beat beat = _beat;
    final _Actor left = _cast[_actIndex % 2];
    final _Actor right = _isBossAct ? _cast.last : _cast[(_actIndex % 2) + 1];
    final bool leftSpeaking = beat.speaker == 0;
    final _Actor speaker = leftSpeaking ? left : right;

    return Scaffold(
      backgroundColor: GrammarTheme.bg,
      body: SafeArea(
        child: Column(
          children: <Widget>[
            _StageTopBar(
              title: widget.chapterTitle,
              actLabel: '第 ${_actIndex + 1} 幕 / 共 ${_acts.length} 幕',
              actTitle: _act.title,
              hearts: _hearts,
              maxHearts: _isBossAct ? 5 : 3,
              candy: _candy,
              combo: _combo,
              progress: (_beatIndex + 1) / _act.beats.length,
              isBossAct: _isBossAct,
              onClose: () => Navigator.of(context).maybePop(),
            ),
            Expanded(
              child: Stack(
                children: <Widget>[
                  const _NightBackdrop(),
                  Positioned.fill(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 40),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: <Widget>[
                          _ActorView(
                            actor: left,
                            active: leftSpeaking,
                            size: 170,
                          ),
                          const Spacer(),
                          _ActorView(
                            actor: right,
                            active: !leftSpeaking,
                            size: _isBossAct ? 190 : 170,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            _DialogueBox(
              speaker: speaker.name,
              beat: beat,
              wrongPick: _wrongPick,
              onOption: _answer,
              onNext: beat.answer == null ? _advance : null,
              hint: _beat.hint,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildIntro() {
    return Scaffold(
      backgroundColor: GrammarTheme.bg,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  IconButton(
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: Icon(
                      Icons.close_rounded,
                      color: GrammarTheme.textSecondary,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '剧场闯关',
                    style: TextStyle(
                      color: GrammarTheme.textSecondary,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 2,
                    ),
                  ),
                ],
              ),
              const Spacer(),
              Text(
                '第 ${widget.chapterNumber} 章',
                style: TextStyle(
                  color: GrammarTheme.limeMuted,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 2,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                widget.chapterTitle,
                style: TextStyle(
                  color: GrammarTheme.textPrimary,
                  fontSize: 34,
                  height: 1.2,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                '${_acts.length} 幕 · 台词里留空 · 一心三命 · 最后一幕是首领战',
                style: TextStyle(
                  color: GrammarTheme.textMuted,
                  fontSize: 15,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 26),
              Row(
                children: <Widget>[
                  for (final _Actor a in _cast.take(3))
                    Padding(
                      padding: const EdgeInsets.only(right: 12),
                      child: CircleAvatar(
                        radius: 30,
                        backgroundColor: GrammarTheme.cardElevated,
                        backgroundImage: AssetImage(a.asset),
                      ),
                    ),
                  const Spacer(),
                ],
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: FilledButton(
                  style: GrammarTheme.primaryButton,
                  onPressed: () => setState(() => _showIntro = false),
                  child: const Text('进入第 1 幕'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildResult() {
    final int stars = _stars;
    return Scaffold(
      backgroundColor: GrammarTheme.bg,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
          children: <Widget>[
            const SizedBox(height: 8),
            Text(
              '本章闯关完成',
              style: TextStyle(
                color: GrammarTheme.textPrimary,
                fontSize: 28,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '${widget.chapterTitle} · 第 ${widget.chapterNumber} 章',
              style: TextStyle(color: GrammarTheme.textMuted, fontSize: 14),
            ),
            const SizedBox(height: 18),
            Row(
              children: <Widget>[
                for (int i = 0; i < 3; i++)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Icon(
                      i < stars ? Icons.star_rounded : Icons.star_outline_rounded,
                      color: i < stars ? GrammarTheme.lime : GrammarTheme.border,
                      size: 40,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            _ResultRow(label: '答对', value: '$_correct / $_totalAnswered'),
            _ResultRow(label: '最高连击', value: 'x$_bestCombo'),
            _ResultRow(label: '糖果', value: '+$_candy'),
            if (_missed.isNotEmpty) ...<Widget>[
              const SizedBox(height: 22),
              Text(
                '错句回顾',
                style: TextStyle(
                  color: GrammarTheme.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              for (final _MissedBeat m in _missed.take(6))
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: GrammarTheme.textPrimary.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        m.hint,
                        style: TextStyle(
                          color: GrammarTheme.limeMuted,
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        m.english,
                        style: TextStyle(
                          color: GrammarTheme.textPrimary,
                          fontSize: 16,
                          height: 1.45,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (m.chinese.isNotEmpty)
                        Text(
                          m.chinese,
                          style: TextStyle(
                            color: GrammarTheme.textMuted,
                            fontSize: 14,
                            height: 1.4,
                          ),
                        ),
                    ],
                  ),
                ),
            ],
            const SizedBox(height: 22),
            SizedBox(
              height: 50,
              child: FilledButton(
                style: GrammarTheme.primaryButton,
                onPressed: _restartAll,
                child: const Text('再闯一次'),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 48,
              child: OutlinedButton(
                onPressed: () => Navigator.of(context).maybePop(),
                child: const Text('回到知识点'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Actor {
  const _Actor(this.name, this.asset);
  final String name;
  final String asset;
}

class _Act {
  const _Act({required this.title, required this.beats});
  final String title;
  final List<_Beat> beats;
}

class _Beat {
  const _Beat({
    required this.speaker,
    required this.english,
    required this.chinese,
    this.answer,
    this.options = const <String>[],
    this.hint = '',
    this.narration = false,
  });

  final int speaker;
  final String english;
  final String chinese;
  final String? answer;
  final List<String> options;
  final String hint;
  final bool narration;
}

class _Cloze {
  const _Cloze({
    required this.blanked,
    required this.answer,
    required this.options,
  });
  final String blanked;
  final String answer;
  final List<String> options;
}

class _MissedBeat {
  const _MissedBeat({
    required this.english,
    required this.chinese,
    required this.hint,
  });
  final String english;
  final String chinese;
  final String hint;
}

class _StageTopBar extends StatelessWidget {
  const _StageTopBar({
    required this.title,
    required this.actLabel,
    required this.actTitle,
    required this.hearts,
    required this.maxHearts,
    required this.candy,
    required this.combo,
    required this.progress,
    required this.isBossAct,
    required this.onClose,
  });

  final String title;
  final String actLabel;
  final String actTitle;
  final int hearts;
  final int maxHearts;
  final int candy;
  final int combo;
  final double progress;
  final bool isBossAct;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            isBossAct
                ? Theme.of(context).colorScheme.errorContainer
                : GrammarTheme.limeSoft,
            Colors.transparent,
          ],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              IconButton(
                onPressed: onClose,
                icon: Icon(Icons.close_rounded, color: GrammarTheme.textSecondary),
              ),
              Expanded(
                child: Text(
                  isBossAct ? '$title · 首领战' : title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: isBossAct
                        ? const Color(0xFFFF8A80)
                        : GrammarTheme.textPrimary,
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
              ),
              const Icon(Icons.star_rounded, color: Color(0xFFFFD54F), size: 18),
              const SizedBox(width: 4),
              Text(
                '$candy',
                style: TextStyle(
                  color: GrammarTheme.textPrimary,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: 12),
              if (combo > 1)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: GrammarTheme.lime.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    'x$combo',
                    style: TextStyle(
                      color: GrammarTheme.limeMuted,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
            ],
          ),
          Row(
            children: <Widget>[
              for (int i = 0; i < maxHearts; i++)
                Padding(
                  padding: const EdgeInsets.only(right: 3),
                  child: Icon(
                    i < hearts ? Icons.favorite_rounded : Icons.favorite_border,
                    color: i < hearts
                        ? const Color(0xFFFF6E6E)
                        : GrammarTheme.border,
                    size: 18,
                  ),
                ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '$actLabel · $actTitle',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: GrammarTheme.textMuted, fontSize: 12),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: progress.clamp(0.0, 1.0),
              minHeight: 4,
              backgroundColor: GrammarTheme.border,
              valueColor: AlwaysStoppedAnimation<Color>(
                isBossAct ? const Color(0xFFFF8A80) : GrammarTheme.lime,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _NightBackdrop extends StatelessWidget {
  const _NightBackdrop();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(0.4, -0.8),
          radius: 1.2,
          colors: <Color>[GrammarTheme.limeSoft, GrammarTheme.bg],
        ),
      ),
      child: Align(
        alignment: const Alignment(0.55, -0.75),
        child: Container(
          width: 54,
          height: 54,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: const RadialGradient(
              colors: <Color>[Color(0xFFF1FFE0), Color(0xFFB9F0C8)],
            ),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: const Color(0xFFB9F0C8).withValues(alpha: 0.4),
                blurRadius: 40,
                spreadRadius: 8,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ActorView extends StatelessWidget {
  const _ActorView({
    required this.actor,
    required this.active,
    required this.size,
  });

  final _Actor actor;
  final bool active;
  final double size;

  @override
  Widget build(BuildContext context) {
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 240),
      opacity: active ? 1 : 0.42,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.end,
          children: <Widget>[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                actor.name,
                style: TextStyle(
                  color: active ? GrammarTheme.limeMuted : GrammarTheme.textMuted,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(height: 6),
            AnimatedScale(
              duration: const Duration(milliseconds: 200),
              scale: active ? 1.0 : 0.92,
              child: Image.asset(
                actor.asset,
                width: size,
                height: size,
                fit: BoxFit.contain,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DialogueBox extends StatelessWidget {
  const _DialogueBox({
    required this.speaker,
    required this.beat,
    required this.wrongPick,
    required this.onOption,
    required this.onNext,
    required this.hint,
  });

  final String speaker;
  final _Beat beat;
  final String? wrongPick;
  final ValueChanged<String> onOption;
  final VoidCallback? onNext;
  final String hint;

  @override
  Widget build(BuildContext context) {
    final List<Widget> lineSpans = <Widget>[];
    final String raw = beat.english;
    final int blankAt = raw.indexOf('____');
    if (blankAt < 0) {
      if (raw.isNotEmpty) {
        lineSpans.add(
          Flexible(
            child: Text(
              raw,
              style: const TextStyle(
                color: Color(0xFFBFF7D4),
                fontSize: 19,
                height: 1.6,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        );
      }
    } else {
      lineSpans.add(
        Flexible(
          child: Text(
            raw.substring(0, blankAt),
            style: const TextStyle(
              color: Color(0xFFBFF7D4),
              fontSize: 19,
              height: 1.6,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      );
      lineSpans.add(
        Container(
          margin: const EdgeInsets.symmetric(horizontal: 2),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 1),
          decoration: BoxDecoration(
            color: GrammarTheme.lime.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(8),
            border: Border(
              bottom: BorderSide(
                color: GrammarTheme.lime.withValues(alpha: 0.7),
                width: 2,
              ),
            ),
          ),
          child: Text(
            '？',
            style: TextStyle(
              color: GrammarTheme.limeMuted,
              fontSize: 19,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
      );
      lineSpans.add(
        Flexible(
          child: Text(
            raw.substring(blankAt + 4),
            style: const TextStyle(
              color: Color(0xFFBFF7D4),
              fontSize: 19,
              height: 1.6,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[Color(0xF2091A13), Color(0xFA06120D)],
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: GrammarTheme.lime.withValues(alpha: 0.16),
        ),
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: Color(0x59000000),
            blurRadius: 24,
            offset: Offset(0, -8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            beat.narration ? '旁白 · $speaker' : speaker,
            style: const TextStyle(
              color: Color(0xFF8CF5B4),
              fontSize: 12,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 8),
          if (beat.chinese.isNotEmpty) ...<Widget>[
            Text(
              beat.chinese,
              style: TextStyle(
                color: GrammarTheme.textPrimary.withValues(alpha: 0.92),
                fontSize: beat.narration ? 19 : 17,
                height: 1.6,
                fontWeight: beat.narration ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
            const SizedBox(height: 8),
          ],
          if (lineSpans.isNotEmpty)
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: lineSpans,
            ),
          if (beat.options.isNotEmpty) ...<Widget>[
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                for (final String opt in beat.options)
                  _OptionChip(
                    label: opt,
                    state: wrongPick == opt
                        ? _OptionState.wrong
                        : (wrongPick != null && beat.answer == opt
                            ? _OptionState.hinted
                            : _OptionState.idle),
                    onTap: () => onOption(opt),
                  ),
              ],
            ),
            if (wrongPick != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '不对，想一想「$hint」这一节的用法',
                  style: const TextStyle(
                    color: Color(0xFFFFBDBD),
                    fontSize: 13,
                  ),
                ),
              ),
          ] else if (onNext != null) ...<Widget>[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: onNext,
                child: Text(
                  '继续 →',
                  style: TextStyle(
                    color: GrammarTheme.limeMuted,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

enum _OptionState { idle, wrong, hinted }

class _OptionChip extends StatelessWidget {
  const _OptionChip({
    required this.label,
    required this.state,
    required this.onTap,
  });

  final String label;
  final _OptionState state;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    Color bg = GrammarTheme.textPrimary.withValues(alpha: 0.06);
    Color border = GrammarTheme.border;
    Color fg = GrammarTheme.textPrimary;
    if (state == _OptionState.wrong) {
      bg = const Color(0x33FF6E6E);
      border = const Color(0xFFFF6E6E);
      fg = const Color(0xFFFFBDBD);
    } else if (state == _OptionState.hinted) {
      border = GrammarTheme.lime.withValues(alpha: 0.6);
    }
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: state == _OptionState.idle ? onTap : null,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: border),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: fg,
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}

class _ResultRow extends StatelessWidget {
  const _ResultRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: <Widget>[
          Text(
            label,
            style: TextStyle(color: GrammarTheme.textMuted, fontSize: 15),
          ),
          const Spacer(),
          Text(
            value,
            style: TextStyle(
              color: GrammarTheme.textPrimary,
              fontSize: 17,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}
