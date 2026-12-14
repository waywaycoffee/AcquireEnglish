import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../authentication/presentation/account_storage.dart';
import '../../authentication/presentation/auth_session.dart';
import '../../daily_path/domain/today_pickups.dart';
import '../../daily_review/domain/daily_review.dart';
import '../../daily_review/presentation/daily_review_provider.dart';
import '../../digital_human/data/digital_human_catalog.dart';
import '../../digital_human/domain/coach_explain_style.dart';
import '../../digital_human/presentation/coach_explain_style_provider.dart';
import '../../home/presentation/learning_dashboard_provider.dart';
import '../../learn_loop/data/learn_loop_client.dart';
import '../../library/presentation/library_catalog_provider.dart';
import '../../library/presentation/library_mock_data.dart';
import '../../navigation/presentation/navigation_destination.dart';
import '../../phrases/presentation/phrase_book_provider.dart';
import '../../reading/domain/reading_chapter_anchors.dart';
import '../../reading/domain/reading_doc.dart';
import '../../reading/presentation/reading_library_provider.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../words/presentation/word_book_provider.dart';
import '../domain/tutor_focus_material.dart';
import 'level_probe_screen.dart';
import 'tutor_audio_overview_sheet.dart';
import 'tutor_more_sheet.dart';
import 'tutor_mastery_path_sheet.dart';
import 'tutor_papermorph_screen.dart';

/// 伴读 home — material-bound companion FSM (current video / novel).
///
/// Q&A + quiz around what the learner is studying. Formal AI oral classroom
/// lives under **私教** (`/private-tutor`), not here.
class AiTutorScreen extends ConsumerStatefulWidget {
  const AiTutorScreen({
    this.materialId = '',
    this.materialType = '',
    super.key,
  });

  final String materialId;
  final String materialType;

  @override
  ConsumerState<AiTutorScreen> createState() => _AiTutorScreenState();
}

final _todayCompanionMaterial =
    FutureProvider.autoDispose<({List<String> words, String context})>(
      (Ref ref) async => _AiTutorScreenState._collectToday(ref),
    );

class _AiTutorScreenState extends ConsumerState<AiTutorScreen> {
  bool _syncFailed = false;
  bool _booting = true;
  bool _preferGuided = true;
  bool _basicBusy = false;
  bool _masteryPathBusy = false;
  Map<String, dynamic>? _today;
  late TutorFocusMaterial _focus;

  LearnLoopClient _loop() => LearnLoopClient(
    apiBaseUrl: ref.read(learningSettingsProvider).resolvedCloudApiBaseUrl,
    authToken: ref.read(authSessionProvider).accessToken,
  );

  bool get _usesToday => _focus.materialType == 'today_journey';

  ({List<String> words, String context}) _todayMaterial() {
    return ref.watch(_todayCompanionMaterial).value ??
        (words: const <String>[], context: '');
  }

  static ({List<String> words, String context}) _collectToday(Ref ref) {
    final DateTime now = DateTime.now();
    final String day = reviewDayKey(now);
    final LearningDailyRecord activity = ref.watch(
      learningActivityProvider.select(
        (LearningActivityState state) => state.today,
      ),
    );
    final DailyReviewState review = ref.watch(dailyReviewProvider);
    final Set<String> words = <String>{};
    final Set<String> lines = <String>{};
    for (final ReviewSource source in ref.watch(reviewSourcesProvider)) {
      final ReviewRecord? record = review.records[source.key];
      final DateTime? lastReview = record?.card.lastReview;
      if (lastReview == null || reviewDayKey(lastReview.toLocal()) != day) {
        continue;
      }
      final String english = source.english.trim();
      if (english.isEmpty) continue;
      final bool isNew =
          record!.firstLearnedAt != null &&
          reviewDayKey(record.firstLearnedAt!.toLocal()) == day;
      if (words.length < 8 && !english.contains(RegExp(r'\s'))) {
        words.add(english);
      }
      if (lines.length < 6) {
        final String example = source.exampleEn.trim();
        lines.add(
          '${isNew ? '今日新学' : '今日复习'}：$english'
          '${example.isEmpty ? '' : '（例句：$example）'}',
        );
      }
    }
    final List<TodayPickup> pickups = todayPickups(
      words: ref.watch(wordBookProvider),
      phrases: ref.watch(phraseBookProvider),
      now: now,
    );
    final List<String> videos = <String>[];
    if (activity.watchedVideoKeys.isNotEmpty) {
      for (final LibraryCourseData course in ref.watch(
        libraryCatalogProvider,
      )) {
        for (final LibraryEpisodeItem episode in course.episodes) {
          if (activity.watchedVideoKeys.contains(episode.id)) {
            videos.add('今日视频：${course.title} · ${episode.title}');
          }
        }
      }
    }
    final List<String> readings = <String>[];
    if (activity.readArticleKeys.isNotEmpty) {
      final ReadingLibraryState library = ref.watch(readingLibraryProvider);
      for (final String id in activity.readArticleKeys.take(2)) {
        final ReadingDoc? doc = library.docById(id);
        if (doc == null) continue;
        readings.add('今日阅读：${doc.title}');
        final int end = (library.progressFor(id)?.offsetChars ?? 0).clamp(
          0,
          doc.plainText.length,
        );
        if (end > 0) {
          final int bodyStart = readingBodyStartOffset(doc.plainText);
          if (end <= bodyStart) continue;
          final int start = (end - 180).clamp(bodyStart, end);
          readings.add('读过的片段：${doc.plainText.substring(start, end)}');
        }
      }
    }
    final List<String> context = <String>[
      ...lines,
      for (final TodayPickup pickup in pickups.take(4))
        for (final String line in pickup.teachLines.take(2))
          '今日素材摘录（${pickup.title}）：$line',
      ...videos.take(2),
      ...readings,
    ];
    final String combined = context.join('\n');
    return (
      words: words.toList(),
      context: combined.length > 750 ? combined.substring(0, 750) : combined,
    );
  }

  @override
  void initState() {
    super.initState();
    _focus = widget.materialId.trim().isEmpty
        ? const TutorFocusMaterial(
            materialId: '',
            materialType: 'today_journey',
            label: '今日学习与复习记录',
          )
        : TutorFocusMaterial.resolve(
            materialId: widget.materialId,
            materialType: widget.materialType,
          );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      // Non-home destinations auto-collapse the rail (PadScaffold).
      unawaited(_boot());
    });
  }

  Future<void> _boot() async {
    setState(() {
      _booting = true;
      _syncFailed = false;
    });
    try {
      await _refreshToday();
    } finally {
      if (mounted) setState(() => _booting = false);
    }
  }

  Future<void> _refreshToday() async {
    try {
      final Map<String, dynamic> today = await _loop().today().timeout(
        const Duration(seconds: 10),
      );
      if (!mounted) return;
      setState(() {
        _today = today;
        _syncFailed = false;
      });
    } catch (_) {
      if (mounted) setState(() => _syncFailed = true);
    }
  }

  Future<void> _openMasteryPath() async {
    if (_masteryPathBusy) return;
    setState(() => _masteryPathBusy = true);
    final ({List<String> words, String context}) material =
        ref.read(_todayCompanionMaterial).value ??
        (words: const <String>[], context: '');
    const String defaultBook = 'gaokao_core';
    try {
      final Map<String, dynamic> res = await _loop().fetchTutorMasteryPath(
        syllabusBookId: defaultBook,
        vocabSample: material.words.take(24).toList(growable: false),
        goal: 'steady_vocab_mastery',
      );
      if (!mounted) return;
      final Map<String, dynamic> path = Map<String, dynamic>.from(
        (res['path'] as Map?) ?? const <String, dynamic>{},
      );
      await showTutorMasteryPathSheet(
        context: context,
        path: path,
        syllabusBookId: '${res['syllabus_book_id'] ?? defaultBook}',
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('掌握路径需要云端伴学服务，当前暂不可用。')));
    } finally {
      if (mounted) setState(() => _masteryPathBusy = false);
    }
  }

  void _openSession({bool guidedFirst = false}) {
    final Uri uri = Uri(
      path: '/ai-tutor/session',
      queryParameters: <String, String>{
        'material': _focus.materialId,
        'type': _focus.materialType,
        if (guidedFirst) 'mode': 'guided' else 'mode': 'ask',
        if (guidedFirst)
          'companion': 'daily_lesson'
        else
          'companion': 'ask_anytime',
      },
    );
    unawaited(context.push(uri.toString()));
  }

  Future<void> _openListenOverview() async {
    final ({List<String> words, String context})? material = _usesToday
        ? ref.read(_todayCompanionMaterial).value
        : null;
    final String passage = (material?.context ?? _focus.subtitle).trim();
    if (passage.length < 24) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('先完成一项学习或选素材，再生成听概要')));
      return;
    }
    await showTutorAudioOverviewSheet(
      context: context,
      ref: ref,
      passage: passage,
      materialId: material == null ? _focus.materialId : 'today_journey',
      title: _focus.label,
    );
  }

  Future<void> _startTodayBasicLesson(
    ({List<String> words, String context})? material,
  ) async {
    if (_basicBusy) return;
    final String token = ref.read(authSessionProvider).accessToken.trim();
    if (token.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请先登录后再开始今日基础课')));
      return;
    }
    final String account = ref.read(studyAccountProvider);
    final String materialId = material == null
        ? _focus.materialId
        : BigInt.parse(
            sha256
                .convert(
                  utf8.encode(
                    jsonEncode(<Object>[material.context, material.words]),
                  ),
                )
                .toString(),
            radix: 16,
          ).toString();
    setState(() => _basicBusy = true);
    try {
      final LearnLoopClient client = _loop();
      final CoachExplainStyle style = ref.read(coachExplainStyleProvider);
      Future<Map<String, dynamic>> generate({
        bool retry = false,
      }) => client.createBasicLesson(
        materialType: _focus.materialType,
        materialId: materialId,
        words: material?.words ?? <String>[_focus.materialId],
        extraContext: material == null
            ? _focus.label
            : (style.speaksChinese
                  ? '请围绕以下学习记录讲解。只有标题时，不要编造原文或台词。\n'
                        '${material.context}'
                  : 'Teach from this study record. If only a title is given, '
                        'do not invent source text or dialogue.\n'
                        '${material.context}'),
        forceRegenerate: retry,
        explainStyle: style.storageValue,
      );
      Map<String, dynamic> lesson = await generate();
      if (!mounted || ref.read(studyAccountProvider) != account) return;
      if (material != null &&
          lesson['source'] == 'fallback' &&
          lesson['cached'] == true) {
        lesson = await generate(retry: true);
      }
      final String scriptId =
          '${lesson['script_id'] ?? lesson['lesson_id'] ?? ''}'.trim();
      if (!mounted || ref.read(studyAccountProvider) != account) return;
      if (scriptId.isEmpty ||
          (material != null && lesson['source'] == 'fallback')) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('基础课生成失败，请稍后重试')));
        return;
      }
      // Paid course surface: Papermorph WebBook (quota on /play).
      Object? pm = lesson['papermorph'];
      if (pm is! Map) {
        pm = <String, dynamic>{
          'title': lesson['title'] ?? '今日伴学课',
          'scenes': lesson['scene_list'] ?? const <dynamic>[],
        };
      }
      await context.push(
        '/ai-tutor/papermorph',
        extra: TutorPapermorphArgs(
          lessonId: scriptId,
          lesson: Map<String, dynamic>.from(pm),
        ),
      );
      if (!mounted) return;
      await _refreshToday();
    } catch (e) {
      if (!mounted) return;
      final String msg = '$e'.contains('402') || '$e'.contains('quota')
          ? '评测服务暂未开通或今日次数已用完，请稍后重试'
          : '基础课暂不可用，请稍后重试';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    } finally {
      if (mounted) setState(() => _basicBusy = false);
    }
  }

  void _openMaterials() {
    unawaited(
      context
          .push(
            Uri(
              path: '/ai-tutor/materials',
              queryParameters: <String, String>{
                'material': _focus.materialId,
                'type': _focus.materialType,
              },
            ).toString(),
          )
          .then((Object? result) {
            if (!mounted || result is! TutorFocusMaterial) return;
            setState(() => _focus = result);
          }),
    );
  }

  double _todayProgress() {
    final Map<String, dynamic> t = _today ?? const <String, dynamic>{};
    final bool guided = t['guided_done'] == true;
    final bool tutor = t['tutor_done'] == true;
    if (guided && tutor) return 1;
    if (guided || tutor) return 0.6;
    final int nodes = int.tryParse('${t['dh_nodes']}') ?? 0;
    if (nodes > 0) return 0.35;
    return 0;
  }

  @override
  Widget build(BuildContext context) {
    final ({List<String> words, String context})? material = _usesToday
        ? _todayMaterial()
        : null;
    final DigitalHumanPersona persona = ref
        .watch(learningSettingsProvider)
        .selectedDigitalHuman;
    final CoachExplainStyle style = ref.watch(coachExplainStyleProvider);
    final String personaName = tutorPersonaDisplayName(
      persona.id,
      persona.displayName,
    );
    final String styleLabel = style.speaksChinese ? '中文老师' : '纯外教';

    return PadScaffold(
      currentDestination: AppNavDestination.aiTutor,
      showContinueLearning: false,
      backgroundColor: AppDesignTokens.softWhite,
      body: ColoredBox(
        color: AppDesignTokens.softWhite,
        child: SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (_booting)
                LinearProgressIndicator(
                  minHeight: 2,
                  color: AppDesignTokens.navAccent,
                  backgroundColor: AppDesignTokens.softGray,
                ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        BackButton(
                          onPressed: () => context.canPop()
                              ? context.pop()
                              : context.go('/oral'),
                        ),
                        const Spacer(),
                        TextButton.icon(
                          onPressed: _openMaterials,
                          icon: const Icon(Icons.library_books_outlined),
                          label: const Text('选择素材'),
                        ),
                      ],
                    ),
                    if (_usesToday &&
                        ref.watch(_todayCompanionMaterial).hasError)
                      ListTile(
                        title: const Text('今日记录暂不可用，可先选择素材'),
                        trailing: TextButton(
                          onPressed: () =>
                              ref.invalidate(_todayCompanionMaterial),
                          child: const Text('重试'),
                        ),
                      ),
                    if (_syncFailed)
                      ListTile(
                        title: const Text('暂时无法同步学习进度'),
                        trailing: TextButton(
                          onPressed: _boot,
                          child: const Text('重试'),
                        ),
                      ),
                    Text(
                      '伴读',
                      style: TextStyle(
                        color: AppDesignTokens.textPrimary,
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '围着当前视频 / 小说 / 绘本交流与出题 · 整节口语课请去「私教」',
                      style: TextStyle(
                        color: AppDesignTokens.textSecondary,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 16),
                    _HeroCard(
                      persona: persona,
                      personaName: personaName,
                      styleLabel: styleLabel,
                      focus: (material?.context.isEmpty ?? false)
                          ? const TutorFocusMaterial(
                              materialId: '',
                              materialType: 'today_journey',
                              label: '完成一项今日学习或复习后即可围绕素材伴读',
                            )
                          : _focus,
                      preferGuided: _preferGuided,
                      onToggleMode: (bool guided) {
                        setState(() => _preferGuided = guided);
                      },
                      onChangeFocus: _openMaterials,
                      onStartAsk: _usesToday
                          ? null
                          : () => _openSession(guidedFirst: false),
                      onStartGuided: _usesToday
                          ? null
                          : () => _openSession(guidedFirst: true),
                    ),
                    const SizedBox(height: 14),
                    if (_usesToday &&
                        material != null &&
                        material.context.isNotEmpty)
                      FilledButton.icon(
                        onPressed: _basicBusy
                            ? null
                            : () => _startTodayBasicLesson(material),
                        icon: const Icon(Icons.school_outlined),
                        label: Text(_basicBusy ? '正在准备课程…' : '用今日素材开始伴读'),
                      ),
                    _TodayLoopStrip(today: _today, onRefresh: _refreshToday),
                    const SizedBox(height: 14),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: _MiniActionCard(
                            title: '换形象 / 讲法',
                            subtitle: '$personaName · $styleLabel',
                            imageAsset: persona.assetPath,
                            onTap: () =>
                                unawaited(context.push('/home/config')),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _MiniActionCard(
                            title: '拍照识词',
                            subtitle: '同一形象讲词根',
                            imageAsset: persona.assetPath,
                            icon: Icons.photo_camera_outlined,
                            onTap: () =>
                                unawaited(context.push('/ai-tutor/photo')),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () =>
                                unawaited(context.push(LevelProbeScreen.route)),
                            icon: Icon(
                              Icons.radar_outlined,
                              color: AppDesignTokens.navAccent,
                              size: 20,
                            ),
                            label: const Text('水平探针（内测）'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppDesignTokens.textPrimary,
                              backgroundColor: AppDesignTokens.appWhite,
                              side: BorderSide(
                                color: AppDesignTokens.borderGray,
                              ),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => unawaited(_openListenOverview()),
                            icon: Icon(
                              Icons.headphones_rounded,
                              color: AppDesignTokens.navAccent,
                              size: 20,
                            ),
                            label: const Text('听概要'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppDesignTokens.textPrimary,
                              backgroundColor: AppDesignTokens.appWhite,
                              side: BorderSide(
                                color: AppDesignTokens.borderGray,
                              ),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        onPressed: () => unawaited(
                          showTutorMoreSheet(
                            context,
                            onMasteryPath: _openMasteryPath,
                            masteryBusy: _masteryPathBusy,
                            onOralPractice: () =>
                                _openSession(guidedFirst: false),
                          ),
                        ),
                        icon: Icon(
                          Icons.more_horiz_rounded,
                          color: AppDesignTokens.textSecondary,
                        ),
                        label: Text(
                          '更多',
                          style: TextStyle(
                            color: AppDesignTokens.textSecondary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    _TodayProgressBar(progress: _todayProgress()),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeroCard extends StatelessWidget {
  const _HeroCard({
    required this.persona,
    required this.personaName,
    required this.styleLabel,
    required this.focus,
    required this.preferGuided,
    required this.onToggleMode,
    required this.onChangeFocus,
    this.onStartAsk,
    this.onStartGuided,
  });

  final DigitalHumanPersona persona;
  final String personaName;
  final String styleLabel;
  final TutorFocusMaterial focus;
  final bool preferGuided;
  final ValueChanged<bool> onToggleMode;
  final VoidCallback? onChangeFocus;
  final VoidCallback? onStartAsk;
  final VoidCallback? onStartGuided;

  @override
  Widget build(BuildContext context) {
    // Phone landscape / foldables: side-by-side like the confirmed mock.
    // Portrait phones still stack, but keep a taller avatar stage.
    final Size size = MediaQuery.sizeOf(context);
    final bool wide = size.width >= 600;
    final Widget avatar = _AvatarStage(
      assetPath: persona.assetPath,
      personaName: personaName,
      styleLabel: styleLabel,
    );
    final Widget panel = _FocusPanel(
      focus: focus,
      preferGuided: preferGuided,
      onToggleMode: onToggleMode,
      onChangeFocus: onChangeFocus,
      onStartAsk: onStartAsk,
      onStartGuided: onStartGuided,
    );

    return Container(
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppDesignTokens.borderGray),
        boxShadow: AppDesignTokens.toyCardShadow,
      ),
      clipBehavior: Clip.antiAlias,
      child: wide
          ? IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Expanded(flex: 5, child: avatar),
                  Expanded(flex: 6, child: panel),
                ],
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                SizedBox(
                  height: (size.height * 0.28).clamp(200.0, 280.0),
                  child: avatar,
                ),
                panel,
              ],
            ),
    );
  }
}

class _AvatarStage extends StatelessWidget {
  const _AvatarStage({
    required this.assetPath,
    required this.personaName,
    required this.styleLabel,
  });

  final String assetPath;
  final String personaName;
  final String styleLabel;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        ColoredBox(color: AppDesignTokens.softGray),
        Image.asset(
          assetPath,
          fit: BoxFit.cover,
          alignment: const Alignment(0, -0.2),
          errorBuilder: (BuildContext context, Object error, StackTrace? st) {
            return ColoredBox(
              color: AppDesignTokens.navAccentSoft,
              child: Icon(
                Icons.person_rounded,
                size: 72,
                color: AppDesignTokens.navAccent,
              ),
            );
          },
        ),
        Positioned(
          left: 12,
          top: 12,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: AppDesignTokens.navAccent,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              '当前形象 · $personaName',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
        Positioned(
          left: 12,
          top: 44,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Text(
              '$styleLabel · 可改',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _FocusPanel extends StatelessWidget {
  const _FocusPanel({
    required this.focus,
    required this.preferGuided,
    required this.onToggleMode,
    required this.onChangeFocus,
    this.onStartAsk,
    this.onStartGuided,
  });

  final TutorFocusMaterial focus;
  final bool preferGuided;
  final ValueChanged<bool> onToggleMode;
  final VoidCallback? onChangeFocus;
  final VoidCallback? onStartAsk;
  final VoidCallback? onStartGuided;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            '今日焦点素材',
            style: TextStyle(
              color: AppDesignTokens.textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '伴读只围着当前视频 / 小说 / 绘本交流与出题',
            style: TextStyle(
              color: AppDesignTokens.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            '当前焦点素材',
            style: TextStyle(
              color: AppDesignTokens.navAccent,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          InkWell(
            onTap: onChangeFocus,
            borderRadius: BorderRadius.circular(12),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              decoration: BoxDecoration(
                color: AppDesignTokens.softWhite,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppDesignTokens.borderGray),
              ),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      focus.label,
                      style: TextStyle(
                        color: AppDesignTokens.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (onChangeFocus != null)
                    Icon(
                      Icons.chevron_right_rounded,
                      color: AppDesignTokens.textSecondary,
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          const SizedBox(height: 10),
          if (onStartAsk != null)
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: onStartAsk,
                style: FilledButton.styleFrom(
                  backgroundColor: AppDesignTokens.navAccent,
                  foregroundColor: AppDesignTokens.onAccent,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: const Text(
                  '随时问伴读',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                ),
              ),
            ),
          if (onStartGuided != null) ...<Widget>[
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: onStartGuided,
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppDesignTokens.textPrimary,
                  side: BorderSide(color: AppDesignTokens.borderGray),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                child: const Text(
                  '素材精讲',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
          const SizedBox(height: 8),
          Text(
            onStartAsk == null
                ? '从今天的学习记录选定焦点，再交流与出题。'
                : '随时问 / 素材精讲都围着当前焦点；整节口语私教课请去侧栏「私教」。',
            style: TextStyle(
              color: AppDesignTokens.textSecondary,
              fontSize: 11,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }
}

class _ModeChip extends StatelessWidget {
  const _ModeChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppDesignTokens.navAccent : AppDesignTokens.softGray,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: selected
                  ? AppDesignTokens.onAccent
                  : AppDesignTokens.textPrimary,
              fontWeight: FontWeight.w700,
              fontSize: 13,
            ),
          ),
        ),
      ),
    );
  }
}

class _TodayLoopStrip extends StatelessWidget {
  const _TodayLoopStrip({required this.today, required this.onRefresh});

  final Map<String, dynamic>? today;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    final Map<String, dynamic> t = today ?? const <String, dynamic>{};
    final bool guided = t['guided_done'] == true;
    final bool tutor = t['tutor_done'] == true;
    final int nodes = int.tryParse('${t['dh_nodes']}') ?? 0;
    final int sessions = int.tryParse('${t['dh_sessions']}') ?? 0;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppDesignTokens.borderGray),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Wrap(
              spacing: 10,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                Text(
                  '今日学习环',
                  style: TextStyle(
                    color: AppDesignTokens.textPrimary,
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                  ),
                ),
                _LoopNode(label: '一节课', done: guided),
                _LoopNode(label: '随时问', done: tutor),
                _LoopNode(label: '节点 $nodes', done: nodes > 0),
                _LoopNode(label: '会话 $sessions', done: sessions > 0),
              ],
            ),
          ),
          IconButton(
            tooltip: '刷新今日',
            onPressed: () => unawaited(onRefresh()),
            icon: Icon(
              Icons.refresh_rounded,
              size: 20,
              color: AppDesignTokens.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _LoopNode extends StatelessWidget {
  const _LoopNode({required this.label, required this.done});

  final String label;
  final bool done;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: done
            ? AppDesignTokens.navAccent.withValues(alpha: 0.18)
            : AppDesignTokens.softGray,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        done ? '$label ✓' : label,
        style: TextStyle(
          color: done
              ? AppDesignTokens.navAccent
              : AppDesignTokens.textSecondary,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _MiniActionCard extends StatelessWidget {
  const _MiniActionCard({
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.imageAsset,
    this.icon,
  });

  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final String? imageAsset;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppDesignTokens.appWhite,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppDesignTokens.borderGray),
          ),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      style: TextStyle(
                        color: AppDesignTokens.textPrimary,
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppDesignTokens.textSecondary,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (imageAsset != null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.asset(
                    imageAsset!,
                    width: 40,
                    height: 40,
                    fit: BoxFit.cover,
                    errorBuilder:
                        (BuildContext context, Object error, StackTrace? st) {
                          return Container(
                            width: 40,
                            height: 40,
                            color: AppDesignTokens.navAccentSoft,
                            child: Icon(
                              icon ?? Icons.person,
                              color: AppDesignTokens.navAccent,
                              size: 20,
                            ),
                          );
                        },
                  ),
                )
              else
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: AppDesignTokens.navAccentSoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    icon ?? Icons.chevron_right,
                    color: AppDesignTokens.navAccent,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TodayProgressBar extends StatelessWidget {
  const _TodayProgressBar({required this.progress});

  final double progress;

  @override
  Widget build(BuildContext context) {
    final int pct = (progress.clamp(0.0, 1.0) * 100).round();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          '今日完成度 $pct%',
          style: TextStyle(
            color: AppDesignTokens.textSecondary,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: progress.clamp(0.0, 1.0),
            minHeight: 8,
            color: AppDesignTokens.navAccent,
            backgroundColor: AppDesignTokens.softGray,
          ),
        ),
      ],
    );
  }
}
