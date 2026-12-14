import 'dart:async';

import 'package:flutter/material.dart';
import '../../../reading/presentation/reading_companion_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../ai_tutor/presentation/immersive_tutor_launch.dart';
import '../../../authentication/presentation/auth_session.dart';
import '../../../grammar/data/grammar_mastery_store.dart';
import '../../../settings/presentation/developer_mode_provider.dart';
import '../../../settings/presentation/settings_provider.dart';
import '../../../shared/data/word_lookup_service.dart';
import '../../../shared/domain/sentence_grammar_analysis.dart';
import '../../../shared/presentation/pad/app_design_tokens.dart';
import '../../../sync/data/acquire_api_client.dart';
import '../../domain/grammar_notebook.dart';
import '../grammar_notebook_provider.dart';

Future<void> showAiGrammarAnalysisSheet(
  BuildContext context, {
  required String english,
  String chinese = '',
  String episodeId = '',
  double? timeSeconds,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppDesignTokens.appWhite,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (BuildContext context) {
      return AiGrammarAnalysisSheet(
        english: english,
        chinese: chinese,
        episodeId: episodeId,
        timeSeconds: timeSeconds,
      );
    },
  );
}

class AiGrammarAnalysisSheet extends ConsumerStatefulWidget {
  const AiGrammarAnalysisSheet({
    required this.english,
    this.chinese = '',
    this.episodeId = '',
    this.timeSeconds,
    this.asFullScreen = false,
    super.key,
  });

  final String english;
  final String chinese;
  final String episodeId;
  final double? timeSeconds;

  /// When true, hide sheet drag handle / close (host screen owns chrome).
  final bool asFullScreen;

  @override
  ConsumerState<AiGrammarAnalysisSheet> createState() =>
      _AiGrammarAnalysisSheetState();
}

class _AiGrammarAnalysisSheetState
    extends ConsumerState<AiGrammarAnalysisSheet> {
  SentenceGrammarAnalysis? _analysis;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool forceRefresh = false}) async {
    setState(() {
      _loading = true;
    });
    final SentenceGrammarAnalysis analysis = await _resolveAnalysis(
      forceRefresh: forceRefresh,
    );
    if (!mounted) return;
    setState(() {
      _analysis = analysis;
      _loading = false;
    });
  }

  Future<SentenceGrammarAnalysis> _resolveAnalysis({
    bool forceRefresh = false,
  }) async {
    final String sentence = widget.english.trim();
    final String chinese = widget.chinese.trim();
    final LearningSettingsState settings = ref.read(learningSettingsProvider);
    final WordLookupService lookup = ref.read(wordLookupServiceProvider);

    if (!forceRefresh) {
      final SentenceGrammarAnalysis? cached =
          await lookup.peekGrammarCache(sentence);
      if (cached != null) return cached;
    }

    // Prefer ECS DeepSeek (fast + server-side key). Local Ollama is fallback only.
    final bool loggedIn = ref.read(authSessionProvider).isLoggedIn;
    if (loggedIn) {
      final Map<String, dynamic>? cloud = await ref
          .read(acquireApiClientProvider)
          .analyzeSentenceGrammar(sentence: sentence, chinese: chinese);
      if (cloud != null) {
        final SentenceGrammarAnalysis parsed = SentenceGrammarAnalysis.fromJson(
          cloud,
          fallbackSentence: sentence,
          sourceLabel: cloud['cached'] == true
              ? '云端 · 已缓存'
              : '云端评测',
        );
        if (parsed.isAvailable) {
          await lookup.putGrammarCache(sentence, parsed);
          return parsed;
        }
      }
    }

    if (!loggedIn) {
      return SentenceGrammarAnalysis.unavailable(
        sentence: sentence,
        message: '请先登录后使用语法解析。',
      );
    }

    if (!ref.read(developerModeProvider)) {
      return SentenceGrammarAnalysis.unavailable(
        sentence: sentence,
        message: '评测服务暂未开通，请稍后重试。',
      );
    }

    return lookup.analyzeSentenceGrammar(
      sentence: sentence,
      chinese: chinese,
      settings: settings,
      forceRefresh: true,
    );
  }

  Future<void> _saveNotebook(SentenceGrammarAnalysis a) async {
    await ref.read(grammarNotebookProvider.notifier).add(
          GrammarNote(
            id: '${DateTime.now().millisecondsSinceEpoch}_${a.sentence.hashCode}',
            sentence: a.sentence,
            episodeId: widget.episodeId,
            structure: a.structureCn,
            grammarPoints: a.grammarPoints
                .map(
                  (SentenceGrammarPoint p) => '${p.title}: ${p.explanation}',
                )
                .toList(),
            keyPhrases: a.keyPhrases
                .map(
                  (SentenceGrammarPhrase p) => '${p.phrase}: ${p.explanation}',
                )
                .toList(),
            translation: a.translationCn,
            createdAtMs: DateTime.now().millisecondsSinceEpoch,
          ),
        );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已写入语法本')),
    );
  }

  (String topicId, String clubId) _mapScaffoldTarget(SentenceGrammarAnalysis a) {
    final String blob = <String>[
      a.structureCn,
      for (final SentenceGrammarPoint p in a.grammarPoints)
        '${p.title} ${p.explanation}',
    ].join(' ').toLowerCase();
    if (blob.contains('时态') || blob.contains('tense')) {
      return ('grammar-tense', 'club.ch03');
    }
    if (blob.contains('定语') || blob.contains('relative') || blob.contains('关系从句')) {
      return ('grammar-relative-clause', 'club.ch14');
    }
    if (blob.contains('名词从句') || blob.contains('noun clause')) {
      return ('grammar-noun-clause', 'club.ch12');
    }
    if (blob.contains('状语') || blob.contains('adverbial')) {
      return ('grammar-adverbial-clause', 'club.ch13');
    }
    if (blob.contains('不定式') || blob.contains('infinitive')) {
      return ('grammar-infinitive', 'club.ch04');
    }
    if (blob.contains('倒装') || blob.contains('inversion')) {
      return ('grammar-inversion', 'club.ch22');
    }
    if (blob.contains('主谓') || blob.contains('agreement')) {
      return ('grammar-subject-verb-agreement', 'club.ch11');
    }
    return ('grammar-basic-sentence-complement', 'club.ch01');
  }

  Future<void> _enrollScaffold(SentenceGrammarAnalysis a) async {
    await _saveNotebook(a);
    final (String topicId, String clubId) = _mapScaffoldTarget(a);
    await ref.read(grammarMasteryProvider.notifier).bump(clubId, delta: 0.15);
    await ref.read(grammarMasteryProvider.notifier).bump(topicId, delta: 0.1);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('已收入脚手架，掌握度上升'),
        action: SnackBarAction(
          label: '查看',
          onPressed: () => context.push(
            '/grammar/topic/${Uri.encodeComponent(topicId)}',
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final double maxHeight = MediaQuery.sizeOf(context).height * 0.88;
    final SentenceGrammarAnalysis? analysis = _analysis;
    final bool ready = !_loading && analysis != null && analysis.isAvailable;
    final bool loggedIn = ref.watch(authSessionProvider).isLoggedIn;

    final Widget body = Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        widget.asFullScreen ? 8 : 12,
        20,
        20,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (!widget.asFullScreen) ...<Widget>[
            Center(
              child: Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: AppDesignTokens.borderGray,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],
          if (loggedIn && widget.english.trim().isNotEmpty) ...<Widget>[
            TextButton.icon(icon: const Icon(Icons.school_outlined), label: const Text('本句外教课'),
              onPressed: () => openCompanionPractice(context, widget.episodeId, '字幕 · 外教课', widget.english, type: 'episode')),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () {
                  Navigator.of(context).pop();
                  unawaited(
                    openImmersiveTutorOrGrammar(
                      context,
                      ref,
                      launch: ImmersiveTutorLaunchContext(
                        contextExcerpt: widget.english.trim(),
                        contextPassage: widget.chinese.trim().isEmpty
                            ? widget.english.trim()
                            : '${widget.english.trim()}\n${widget.chinese.trim()}',
                        timedMediaId: widget.episodeId.trim(),
                        timeSeconds: widget.timeSeconds,
                        materialId: widget.episodeId.trim().isEmpty
                            ? 'subtitle'
                            : widget.episodeId.trim(),
                        materialType: 'episode',
                        chinese: widget.chinese.trim(),
                      ),
                      episodeId: widget.episodeId,
                    ),
                  );
                },
                icon: const Icon(Icons.psychology_alt_outlined, size: 18),
                label: const Text('改用随时问伴读'),
              ),
            ),
            const SizedBox(height: 4),
          ],
          Row(
            children: <Widget>[
              if (!widget.asFullScreen)
                Expanded(
                  child: Text(
                    'AI 语法解析',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: AppDesignTokens.textPrimary,
                    ),
                  ),
                )
              else
                const Spacer(),
              if (ready) ...<Widget>[
                TextButton(
                  onPressed: () => _enrollScaffold(analysis),
                  child: Text(
                    '收入脚手架',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: AppDesignTokens.brandTeal,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => _saveNotebook(analysis),
                  child: Text(
                    '存语法本',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: AppDesignTokens.primaryBlue,
                    ),
                  ),
                ),
              ],
              if (!_loading)
                IconButton(
                  tooltip: '重新解析',
                  onPressed: () => _load(forceRefresh: true),
                  icon: const Icon(Icons.refresh_rounded),
                ),
              if (!widget.asFullScreen)
                IconButton(
                  tooltip: '关闭',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: _loading
                ? _LoadingBody(sentence: widget.english)
                : analysis == null
                    ? const SizedBox.shrink()
                    : _GrammarAnalysisBody(
                        analysis: analysis,
                        onRetry: () => _load(forceRefresh: true),
                      ),
          ),
        ],
      ),
    );

    if (widget.asFullScreen) {
      return ColoredBox(color: AppDesignTokens.softWhite, child: body);
    }

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: body,
      ),
    );
  }
}

class _LoadingBody extends StatelessWidget {
  const _LoadingBody({required this.sentence});

  final String sentence;

  @override
  Widget build(BuildContext context) {
    return ListView(
      children: <Widget>[
        _SentenceBlock(text: sentence, showChips: false),
        const SizedBox(height: 48),
        Center(
          child: SizedBox(
            width: 36,
            height: 36,
            child: CircularProgressIndicator(
              strokeWidth: 3,
              color: AppDesignTokens.primaryBlue,
            ),
          ),
        ),
        const SizedBox(height: 14),
        Center(
          child: Text(
            '云端解析中…通常 2–5 秒',
            style: TextStyle(
              color: AppDesignTokens.textSecondary,
              fontWeight: FontWeight.w700,
              fontSize: 14,
            ),
          ),
        ),
      ],
    );
  }
}

class _GrammarAnalysisBody extends StatelessWidget {
  const _GrammarAnalysisBody({
    required this.analysis,
    required this.onRetry,
  });

  final SentenceGrammarAnalysis analysis;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    if (!analysis.isAvailable) {
      return ListView(
        children: <Widget>[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppDesignTokens.softGray,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppDesignTokens.borderGray),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  _friendlyGrammarError(analysis.errorMessage),
                  style: TextStyle(
                    fontSize: 15,
                    height: 1.5,
                    fontWeight: FontWeight.w700,
                    color: AppDesignTokens.textPrimary,
                  ),
                ),
                const SizedBox(height: 14),
                FilledButton(
                  onPressed: onRetry,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppDesignTokens.primaryBlue,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: Text('重试'),
                ),
              ],
            ),
          ),
        ],
      );
    }

    final List<_NumberedSection> sections = <_NumberedSection>[
      if (analysis.translationCn.isNotEmpty)
        _NumberedSection(index: 1, title: '句子翻译', body: analysis.translationCn),
      if (analysis.structureCn.isNotEmpty)
        _NumberedSection(index: 2, title: '句子结构', body: analysis.structureCn),
      if (analysis.tenseVoiceCn.isNotEmpty)
        _NumberedSection(index: 3, title: '时态语态', body: analysis.tenseVoiceCn),
      if (analysis.keyPhrases.isNotEmpty)
        _NumberedSection(
          index: 4,
          title: '重点短语',
          body: analysis.keyPhrases
              .map(
                (SentenceGrammarPhrase p) => p.explanation.isEmpty
                    ? p.phrase
                    : '${p.phrase}：${p.explanation}',
              )
              .join('\n'),
        ),
      if (analysis.grammarPoints.isNotEmpty)
        _NumberedSection(
          index: 5,
          title: '语法要点',
          body: analysis.grammarPoints
              .map(
                (SentenceGrammarPoint p) => p.explanation.isEmpty
                    ? p.title
                    : '${p.title}：${p.explanation}',
              )
              .join('\n'),
        ),
      if (analysis.learningTipCn.trim().isNotEmpty)
        _NumberedSection(index: 6, title: '学习提示', body: analysis.learningTipCn),
    ];

    // Renumber in case some fields are missing.
    final List<_NumberedSection> numbered = <_NumberedSection>[
      for (int i = 0; i < sections.length; i++)
        _NumberedSection(
          index: i + 1,
          title: sections[i].title,
          body: sections[i].body,
        ),
    ];

    return ListView(
      children: <Widget>[
        _SentenceBlock(text: analysis.sentence, showChips: true),
        const SizedBox(height: 14),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: AppDesignTokens.appWhite,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppDesignTokens.borderGray),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              for (int i = 0; i < numbered.length; i++) ...<Widget>[
                if (i > 0) const SizedBox(height: 18),
                Text(
                  '${numbered[i].index}. ${numbered[i].title}',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: AppDesignTokens.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  numbered[i].body,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.55,
                    fontWeight: FontWeight.w600,
                    color: AppDesignTokens.textPrimary,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        Text(
          '来源：${analysis.sourceLabel}',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: AppDesignTokens.textSecondary,
          ),
        ),
      ],
    );
  }
}

String _friendlyGrammarError(String? raw) {
  if (raw == null || raw.trim().isEmpty) {
    return '语法解析暂不可用，请稍后重试。';
  }
  final String message = raw.trim();
  if (message.contains('请先选择') || message.contains('请先登录')) {
    return message;
  }
  if (message.contains('评测服务暂未开通')) {
    return message;
  }
  if (RegExp(r'设置|API\s*Key|密钥|DeepSeek|Ollama|OpenRouter|SiliconFlow', caseSensitive: false)
      .hasMatch(message)) {
    if (message.contains('鉴权') || message.contains('401') || message.contains('403')) {
      return '请先登录后再试。';
    }
    return '评测服务暂未开通，请稍后重试。';
  }
  if (message.contains('超时') ||
      message.contains('不可用') ||
      message.contains('失败') ||
      message.contains('忙碌')) {
    return '请稍后重试。';
  }
  return message;
}

class _NumberedSection {
  const _NumberedSection({
    required this.index,
    required this.title,
    required this.body,
  });

  final int index;
  final String title;
  final String body;
}

class _SentenceBlock extends StatelessWidget {
  const _SentenceBlock({
    required this.text,
    this.showChips = false,
  });

  final String text;
  final bool showChips;

  List<String> get _chips {
    final List<String> raw = text
        .split(RegExp(r'\s+'))
        .map((String s) => s.trim())
        .where((String s) => s.isNotEmpty)
        .toList();
    if (raw.length <= 6) return raw;
    return <String>[
      ...raw.take(4),
      '${raw.skip(4).take(2).join(' ')}…',
    ];
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppDesignTokens.softGray,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppDesignTokens.borderGray),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            text,
            style: TextStyle(
              fontSize: 16,
              height: 1.4,
              fontWeight: FontWeight.w700,
              color: AppDesignTokens.textPrimary,
            ),
          ),
          if (showChips && _chips.isNotEmpty) ...<Widget>[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: <Widget>[
                for (final String chip in _chips)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: AppDesignTokens.infoSoft,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: AppDesignTokens.primaryBlue.withValues(
                          alpha: AppDesignTokens.isDark ? 0.35 : 0.45,
                        ),
                      ),
                    ),
                    child: Text(
                      chip,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: AppDesignTokens.primaryBlue,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
