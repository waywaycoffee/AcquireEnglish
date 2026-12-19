import 'dart:async';

import '../../ai_tutor/presentation/page_companion.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../word_guard/presentation/fx/reward_events.dart';
import '../../authentication/presentation/auth_session.dart';
import '../../daily_review/domain/daily_review.dart';
import '../../daily_review/domain/memory_item.dart';
import '../../daily_review/presentation/daily_review_provider.dart';
import '../../membership/domain/free_trial_seeds.dart';
import '../../membership/domain/module_access.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/arcade_hub_theme.dart';
import '../../shared/presentation/pad/arcade_quiz.dart';
import '../../sync/data/acquire_api_client.dart';
import '../../shared/presentation/grammar_split_button.dart';
import '../data/exam_error_book_store.dart';
import '../data/exam_generated_bank.dart';
import '../data/exam_progress_store.dart';
import '../domain/exam_fsrs.dart';
import '../domain/exam_pack.dart';
import '../domain/exam_profile.dart';
import 'exam_listening_audio_bar.dart';
import 'exam_pack_provider.dart';
import 'exam_profile_provider.dart';

/// Unified objective practice: vocab / grammar / listening / reading / mock.
class ExamSessionScreen extends ConsumerStatefulWidget {
  const ExamSessionScreen({
    super.key,
    required this.skill,
    this.mock = false,
    this.grammarTag,
    this.listeningHideScript = true,
    this.timedListeningSeconds = 0,
  });

  /// vocab | grammar | listening | reading | mock
  final String skill;
  final bool mock;
  final String? grammarTag;
  /// When true (default), listening script stays hidden until user expands.
  final bool listeningHideScript;
  /// P1 listening mock: overall countdown (0 = off).
  final int timedListeningSeconds;

  @override
  ConsumerState<ExamSessionScreen> createState() => _ExamSessionScreenState();
}

class _SessionQ {
  const _SessionQ({
    required this.id,
    required this.prompt,
    required this.options,
    required this.answer,
    this.contextText = '',
    this.explain = '',
    this.skill = 'vocab',
    this.audioUrl = '',
    this.grammarTag = '',
  });

  final String id;
  final String prompt;
  final List<String> options;
  final String answer;
  final String contextText;
  final String explain;
  final String skill;
  final String audioUrl;
  final String grammarTag;
}

class _ExamSessionScreenState extends ConsumerState<ExamSessionScreen> implements CompanionSource {
  @override
  Future<CompanionPassage> prepareCompanion() async {
    if (!_ready || _finished || _index >= _qs.length) {
      return CompanionPassage(_title, '');
    }
    final _SessionQ question = _qs[_index];
    return CompanionPassage(_title, [
      question.contextText,
      question.prompt,
      ...question.options,
    ].join('\n'), id: question.id);
  }

  List<_SessionQ> _qs = const <_SessionQ>[];
  int _index = 0;
  int _correct = 0;
  int _wrong = 0;
  String? _selected;
  bool _ready = false;
  bool _finished = false;
  int _secondsLeft = 0;
  Timer? _timer;
  String _title = '专项练习';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_boot()));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  List<ExamMcq> _bankMcqs(String familyId, String skill) {
    final List<Map<String, dynamic>> rows = ref
        .read(examGeneratedBankProvider)
        .itemsFor(familyId: familyId, skill: skill);
    final List<ExamMcq> out = <ExamMcq>[];
    for (final Map<String, dynamic> row in rows) {
      // Flat MCQ rows (grammar/vocab/mock).
      if (row.containsKey('prompt') && row.containsKey('options')) {
        try {
          out.add(ExamMcq.fromJson(row));
        } catch (_) {}
        continue;
      }
      // Passage / script wrappers.
      final Object? questions = row['questions'];
      if (questions is! List) continue;
      for (final Object? q in questions) {
        if (q is! Map) continue;
        try {
          out.add(ExamMcq.fromJson(Map<String, dynamic>.from(q)));
        } catch (_) {}
      }
    }
    return out;
  }

  List<ExamListeningItem> _bankListening(String familyId) {
    final List<Map<String, dynamic>> rows = ref
        .read(examGeneratedBankProvider)
        .itemsFor(familyId: familyId, skill: 'listening');
    final List<ExamListeningItem> out = <ExamListeningItem>[];
    for (final Map<String, dynamic> row in rows) {
      try {
        out.add(ExamListeningItem.fromJson(row));
      } catch (_) {}
    }
    return out;
  }

  List<ExamReadingItem> _bankReading(String familyId) {
    final List<Map<String, dynamic>> rows = ref
        .read(examGeneratedBankProvider)
        .itemsFor(familyId: familyId, skill: 'reading');
    final List<ExamReadingItem> out = <ExamReadingItem>[];
    for (final Map<String, dynamic> row in rows) {
      try {
        out.add(ExamReadingItem.fromJson(row));
      } catch (_) {}
    }
    return out;
  }

  Future<void> _boot() async {
    final ExamPack? pack = await ref.read(examPackProvider.future);
    if (!mounted) return;
    if (pack == null) {
      setState(() {
        _ready = true;
        _qs = const <_SessionQ>[];
        _title = '暂无题包';
      });
      return;
    }

    final String familyId =
        ref.read(examProfileProvider).familyId ?? pack.familyId;
    final List<_SessionQ> built = <_SessionQ>[];
    final List<String> skills = widget.mock
        ? (pack.mockSections.isEmpty
            ? <String>['vocab', 'listening', 'reading']
            : pack.mockSections.where((String s) => s != 'writing' && s != 'speaking').toList())
        : <String>[widget.skill];

    final bool examUnlocked = widget.mock
        ? true
        : await resolveModuleUnlocked(ref, 'exam');
    final bool previewOnly = !widget.mock && !examUnlocked;

    for (final String skill in skills) {
      if (skill == 'vocab') {
        final List<ExamMcq> vocabItems = previewOnly && widget.skill == 'vocab'
            ? _seedExamVocab(pack)
            : <ExamMcq>[
                ...pack.vocab,
                ..._bankMcqs(familyId, 'vocab'),
              ];
        for (final ExamMcq q in vocabItems) {
          built.add(
            _SessionQ(
              id: q.id,
              prompt: q.prompt,
              options: q.options,
              answer: q.answer,
              explain: q.explain,
              skill: 'vocab',
            ),
          );
        }
      } else if (skill == 'grammar') {
        List<ExamMcq> items = <ExamMcq>[
          ...pack.grammar,
          ..._bankMcqs(familyId, 'grammar'),
        ];
        final String? tag = widget.grammarTag;
        if (tag != null && tag.isNotEmpty) {
          items = items
              .where((ExamMcq q) => grammarTagForPrompt(q.prompt) == tag)
              .toList(growable: false);
          if (items.isEmpty) {
            items = <ExamMcq>[
              ...pack.grammar,
              ..._bankMcqs(familyId, 'grammar'),
            ];
          }
        }
        if (previewOnly) {
          items = items.take(kModuleFreePreviewCount).toList(growable: false);
        }
        for (final ExamMcq q in items) {
          built.add(
            _SessionQ(
              id: q.id,
              prompt: q.prompt,
              options: q.options,
              answer: q.answer,
              explain: q.explain,
              skill: 'grammar',
              grammarTag: grammarTagForPrompt(q.prompt),
            ),
          );
        }
      } else if (skill == 'listening') {
        final List<ExamListeningItem> items = previewOnly
            ? _seedExamListening(pack)
            : <ExamListeningItem>[
                ...pack.listening,
                ..._bankListening(familyId),
              ];
        for (final ExamListeningItem item in items) {
          for (final ExamMcq q in item.questions) {
            built.add(
              _SessionQ(
                id: '${item.id}_${q.id}',
                prompt: q.prompt,
                options: q.options,
                answer: q.answer,
                explain: q.explain,
                contextText: item.script,
                audioUrl: item.audioUrl,
                skill: 'listening',
              ),
            );
          }
        }
      } else if (skill == 'reading') {
        final List<ExamReadingItem> items = previewOnly
            ? _seedExamReading(pack)
            : <ExamReadingItem>[
                ...pack.reading,
                ..._bankReading(familyId),
              ];
        for (final ExamReadingItem item in items) {
          for (final ExamMcq q in item.questions) {
            built.add(
              _SessionQ(
                id: '${item.id}_${q.id}',
                prompt: q.prompt,
                options: q.options,
                answer: q.answer,
                explain: q.explain,
                contextText: '${item.title}\n\n${item.passage}',
                skill: 'reading',
              ),
            );
          }
        }
      }
    }

    setState(() {
      _qs = built;
      _ready = true;
      _title = widget.mock
          ? '${pack.title} · 模考'
          : previewOnly
              ? '${pack.title} · ${widget.skill} · 免费体验'
              : '${pack.title} · ${widget.skill}';
      _secondsLeft = widget.mock
          ? pack.mockMinutes * 60
          : (widget.timedListeningSeconds > 0
              ? widget.timedListeningSeconds
              : 0);
    });

    if (previewOnly &&
        mounted &&
        (widget.skill == 'listening' ||
            widget.skill == 'reading' ||
            widget.skill == 'vocab' ||
            widget.skill == 'grammar')) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '永久免费体验为预下载默认题（约 $kModuleFreePreviewCount 份）；'
            '已加入的免费题不会变为付费。开通月卡 / 年卡可练习全部内容。',
          ),
          action: SnackBarAction(
            label: '开通',
            onPressed: () =>
                showModulePaywall(context, moduleCode: 'exam'),
          ),
        ),
      );
    }
    if ((widget.mock || widget.timedListeningSeconds > 0) &&
        _secondsLeft > 0) {
      _timer = Timer.periodic(const Duration(seconds: 1), (Timer t) {
        if (!mounted) return;
        if (_secondsLeft <= 1) {
          t.cancel();
          unawaited(_finish());
          return;
        }
        setState(() => _secondsLeft -= 1);
      });
    }
  }

  Future<void> _answer(String option) async {
    if (_selected != null || _finished || _qs.isEmpty) return;
    final _SessionQ q = _qs[_index];
    final bool ok = option == q.answer;
    setState(() {
      _selected = option;
      if (ok) {
        _correct += 1;
      } else {
        _wrong += 1;
      }
    });

    final ExamProfile profile = ref.read(examProfileProvider);
    final String familyId = profile.familyId ?? '';
    if (!ok) {
      await ref.read(examErrorBookProvider.notifier).add(
            ExamErrorItem(
              id: 'sess_${q.id}_${DateTime.now().millisecondsSinceEpoch}',
              familyId: familyId,
              skill: q.skill,
              prompt: q.prompt,
              wrongAnswer: option,
              correctAnswer: q.answer,
              note: q.explain,
              createdAtMs: DateTime.now().millisecondsSinceEpoch,
            ),
          );
      await ref.read(dailyReviewProvider.notifier).ingestMemoryItem(
            MemoryItem(
              key: 'examq:${q.id}',
              kind: ReviewKind.sentence,
              question: q.prompt,
              answer: q.answer,
              english: q.answer,
              chinese: option,
              sourceLabel: familyId.isEmpty
                  ? 'exam'
                  : examTagForFamily(familyId),
              origin: 'exam_auto',
              createdAtMs: DateTime.now().millisecondsSinceEpoch,
            ),
          );
    }

    await Future<void>.delayed(const Duration(milliseconds: 400));
    if (!mounted) return;
    if (_index >= _qs.length - 1) {
      await _finish();
    } else {
      setState(() {
        _index += 1;
        _selected = null;
      });
    }
  }

  Future<void> _finish() async {
    if (_finished) return;
    _timer?.cancel();
    setState(() => _finished = true);
    final String familyId = ref.read(examProfileProvider).familyId ?? '';
    await ref.read(examProgressProvider.notifier).recordPractice(
          familyId: familyId,
          correct: _correct,
          wrong: _wrong,
          mock: widget.mock,
        );
    if (!mounted) return;
    final int total = _correct + _wrong;
    if (total > 0) {
      ref.read(rewardBusProvider).completeTask(widget.mock ? '模拟考试' : '专项练习');
    }
    final bool readingPass = widget.skill == 'reading' &&
        total > 0 &&
        _correct * 100 >= total * 60;
    if (readingPass && ref.read(authSessionProvider).isLoggedIn) {
      try {
        await ref
            .read(acquireApiClientProvider)
            .commerceEarnPoints(reason: 'reading_quiz_pass');
      } catch (_) {}
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        backgroundColor: AppDesignTokens.appWhite,
        title: Text(
          widget.mock ? '模考结束' : '练习结束',
          style: TextStyle(color: AppDesignTokens.textPrimary),
        ),
        content: Text(
          '正确 $_correct · 错误 $_wrong\n错题已入错题本并回流 FSRS。',
          style: TextStyle(color: AppDesignTokens.textSecondary),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('关闭'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(context);
              context.push('/exam/errorbook');
            },
            child: const Text('错题本'),
          ),
        ],
      ),
    );
    if (mounted) context.pop();
  }

  String get _clock {
    final int m = _secondsLeft ~/ 60;
    final int s = _secondsLeft % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) {
      return ArcadeQuizScaffold(
        title: _title,
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    if (_qs.isEmpty) {
      return ArcadeQuizScaffold(
        title: _title,
        body: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                '当前考试族暂无客观题。请确认已登录，或更换考试目标。',
                style: TextStyle(
                  color: context.arcade.snow,
                  fontWeight: FontWeight.w700,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 12),
              ArcadeQuizCta(
                label: '选择考试',
                onPressed: () => context.push('/exam/select'),
              ),
            ],
          ),
        ),
      );
    }

    final _SessionQ q = _qs[_index.clamp(0, _qs.length - 1)];
    final arcade = context.arcade;
    return ArcadeQuizScaffold(
      title: _title,
      chip: (widget.mock || widget.timedListeningSeconds > 0)
          ? _clock
          : '${_index + 1}/${_qs.length}',
      actions: <Widget>[
        GrammarSplitButton(
          english: q.prompt,
          iconOnly: true,
        ),
      ],
      body: Column(
        children: <Widget>[
          ArcadeQuizMeta(
            left: q.skill,
            right: '${_index + 1} / ${_qs.length}',
          ),
          ArcadeSegmentedProgress(total: _qs.length, index: _index),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 16),
              children: <Widget>[
                ArcadeStemCard(
                  tags: <Widget>[
                    ArcadeTag(widget.mock ? '模考' : '练习'),
                    if (q.grammarTag.isNotEmpty) ArcadeTag(q.grammarTag, ghost: true),
                  ],
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      if (q.skill == 'listening') ...<Widget>[
                        ExamListeningAudioBar(
                          script: q.contextText,
                          audioUrl: q.audioUrl,
                          hideScript: widget.listeningHideScript,
                        ),
                        const SizedBox(height: 10),
                      ] else if (q.contextText.isNotEmpty) ...<Widget>[
                        Text(
                          q.contextText,
                          style: TextStyle(
                            color: arcade.mist,
                            height: 1.45,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],
                      Text(
                        q.prompt,
                        style: TextStyle(
                          color: arcade.snow,
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                for (int i = 0; i < q.options.length; i++)
                  ArcadeOption(
                    label: String.fromCharCode(65 + i),
                    text: q.options[i],
                    state: _selected == null
                        ? ArcadeOptionState.idle
                        : q.options[i] == q.answer
                            ? ArcadeOptionState.correct
                            : q.options[i] == _selected
                                ? ArcadeOptionState.wrong
                                : ArcadeOptionState.idle,
                    onTap: _selected == null && !_finished
                        ? () => unawaited(_answer(q.options[i]))
                        : null,
                  ),
                if (_selected != null) ...<Widget>[
                  ArcadeFeedbackBanner(
                    ok: _selected == q.answer,
                    text: _selected == q.answer
                        ? '答对了'
                        : '答错了 · 正确答案：${q.answer}',
                  ),
                  GrammarSplitButton(
                    english: q.prompt,
                    chinese: '正确答案：${q.answer}',
                    compact: true,
                  ),
                  if (q.skill == 'grammar')
                    TextButton(
                      onPressed: () => context.push(
                        '/writing?prompt=${Uri.encodeComponent("请用正确语法改写：${q.prompt}")}'
                        '&rubric=gaokao&title=${Uri.encodeComponent("语法联动写作")}',
                      ),
                      child: Text(
                        '用写作巩固这个考点',
                        style: TextStyle(color: arcade.snow),
                      ),
                    ),
                ],
                Text(
                  '已对 $_correct · 已错 $_wrong',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: arcade.mist,
                  ),
                ),
                if (widget.mock || widget.timedListeningSeconds > 0)
                  TextButton(
                    onPressed: _finished ? null : () => unawaited(_finish()),
                    child: Text('提前交卷', style: TextStyle(color: arcade.snow)),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

List<ExamMcq> _seedExamVocab(ExamPack pack) {
  final Set<String> want = freeTrialSeedsFor('exam')
      .where((FreeTrialSeedItem s) => s.skill == 'vocab')
      .map((FreeTrialSeedItem s) => s.itemId)
      .where((String id) => id.isNotEmpty)
      .toSet();
  final List<ExamMcq> hit = pack.vocab
      .where((ExamMcq item) => want.contains(item.id))
      .toList(growable: false);
  if (hit.isNotEmpty) return hit;
  return pack.vocab.take(kModuleFreePreviewCount).toList(growable: false);
}

List<ExamListeningItem> _seedExamListening(ExamPack pack) {
  final Set<String> want = freeTrialSeedsFor('exam')
      .where((FreeTrialSeedItem s) => s.skill == 'listening')
      .map((FreeTrialSeedItem s) => s.itemId)
      .where((String id) => id.isNotEmpty)
      .toSet();
  final List<ExamListeningItem> hit = pack.listening
      .where((ExamListeningItem item) => want.contains(item.id))
      .toList(growable: false);
  if (hit.isNotEmpty) return hit;
  return pack.listening.take(kModuleFreePreviewCount).toList(growable: false);
}

List<ExamReadingItem> _seedExamReading(ExamPack pack) {
  final Set<String> want = freeTrialSeedsFor('exam')
      .where((FreeTrialSeedItem s) => s.skill == 'reading')
      .map((FreeTrialSeedItem s) => s.itemId)
      .where((String id) => id.isNotEmpty)
      .toSet();
  final List<ExamReadingItem> hit = pack.reading
      .where((ExamReadingItem item) => want.contains(item.id))
      .toList(growable: false);
  if (hit.isNotEmpty) return hit;
  return pack.reading.take(kModuleFreePreviewCount).toList(growable: false);
}
