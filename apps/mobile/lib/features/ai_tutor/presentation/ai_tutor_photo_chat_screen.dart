import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../authentication/presentation/auth_session.dart';
import '../../digital_human/data/digital_human_catalog.dart';
import '../../digital_human/data/scene_word_recognizer.dart';
import '../../digital_human/domain/coach_animation_timeline.dart';
import '../../digital_human/domain/coach_explain_style.dart';
import '../../digital_human/domain/scene_word_label.dart';
import '../../digital_human/domain/scene_word_label_layout.dart';
import '../../digital_human/presentation/coach_explain_style_provider.dart';
import '../../digital_human/presentation/guided_lesson_layer.dart';
import '../../digital_human/presentation/widgets/cartoon_coach_sprite.dart';
import '../../navigation/presentation/navigation_destination.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../words/presentation/word_book_provider.dart';
import '../domain/tutor_focus_material.dart';
import 'companion_course_chrome.dart';

/// 拍照识词 under tutor IA — scenic 互动识词课 lobby (approved photo-tutor-course).
/// Same persona / explain style as 伴学 · 数字人 — not a free-chat side door.
class AiTutorPhotoChatScreen extends ConsumerStatefulWidget {
  const AiTutorPhotoChatScreen({super.key});

  @override
  ConsumerState<AiTutorPhotoChatScreen> createState() =>
      _AiTutorPhotoChatScreenState();
}

class _AiTutorPhotoChatScreenState
    extends ConsumerState<AiTutorPhotoChatScreen> {
  String? _imagePath;
  List<SceneWordLabel> _labels = const <SceneWordLabel>[];
  final Set<String> _saved = <String>{};
  bool _busy = false;
  String _status = '';
  int _freeUsed = 0;
  static const int _freeQuota = 3;

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: CompanionCourseTokens.cardSolid,
      ),
    );
  }

  bool _isInWordbook(String word) {
    final String lemma = normalizeWord(word);
    if (lemma.isEmpty) return false;
    return ref.read(wordBookProvider).any(
          (WordEntry e) => e.favorite && e.word == lemma,
        );
  }

  bool _collectPhotoWordQuiet(SceneWordLabel label) {
    final String lemma = normalizeWord(label.word);
    if (lemma.isEmpty) return false;
    return ref.read(wordBookProvider.notifier).addFavoriteWord(
          rawWord: lemma,
          episodeId:
              'photo_tutor:${DateTime.now().toIso8601String().substring(0, 10)}',
          course: '拍照识词',
          episode: '互动识词课',
          time: DateTime.now().toIso8601String(),
          lineKey: 'photo:$lemma:${DateTime.now().millisecondsSinceEpoch}',
          sentence: 'I can see a $lemma in this photo.',
          chinese: label.chinese,
          generatedDefinition: label.chinese.isEmpty
              ? null
              : '${label.phonetic.isEmpty ? '' : '${label.phonetic} · '}${label.chinese}',
        );
  }

  void _collectPhotoWord(SceneWordLabel label) {
    final String lemma = normalizeWord(label.word);
    if (lemma.isEmpty) return;
    final bool already = _isInWordbook(lemma);
    final bool ok = _collectPhotoWordQuiet(label);
    if (!mounted) return;
    setState(() => _saved.add(label.word));
    if (!ok) {
      _toast('无法收藏「$lemma」');
      return;
    }
    _toast(already ? '已在生词本：$lemma（已保留开课）' : '已收藏「$lemma」到生词本');
  }

  void _toggleRetainWord(SceneWordLabel label) {
    final String key = label.word;
    if (_saved.contains(key)) {
      setState(() => _saved.remove(key));
      return;
    }
    _collectPhotoWord(label);
  }

  Future<void> _pick(ImageSource source) async {
    if (_busy) return;
    if (_freeUsed >= _freeQuota) {
      _toast('今日免费识词次数已用完，明天再来或开通会员后继续。');
      return;
    }
    setState(() {
      _busy = true;
      _status = '打开相机/相册…';
    });
    try {
      final XFile? shot = await ImagePicker().pickImage(
        source: source,
        maxWidth: 1600,
        imageQuality: 88,
      );
      if (shot == null) {
        if (mounted) {
          setState(() {
            _busy = false;
            _status = '';
          });
        }
        return;
      }
      if (!mounted) return;
      setState(() {
        _imagePath = shot.path;
        _labels = const <SceneWordLabel>[];
        _saved.clear();
        _status = '正在识别画面里的单词…';
      });

      final LearningSettingsState settings =
          ref.read(learningSettingsProvider);
      final SceneWordRecognizer recognizer =
          ref.read(sceneWordRecognizerProvider);
      List<SceneWordLabel> labels = const <SceneWordLabel>[];
      String status = '';

      final bool loggedIn = ref.read(authSessionProvider).isLoggedIn;
      if (loggedIn) {
        try {
          labels = await recognizer.refineWithCloud(
            shot.path,
            settings: settings,
            seed: const <SceneWordLabel>[],
          );
          status = labels.isEmpty
              ? '没有识别到可学的词，换个角度再拍一次'
              : '已识别 ${labels.length} 个词，点标签收藏进生词本并保留开课';
        } catch (error) {
          try {
            labels = await recognizer.recognize(
              shot.path,
              settings: settings,
            );
            status = labels.isEmpty
                ? '云端识词暂不可用，端上也没标出词，请重拍'
                : '云端暂不可用，已用端上快标 ${labels.length} 个词';
          } catch (_) {
            status = '识词失败，请检查登录与网络后重试';
            _toast('识词失败：${error.toString()}');
          }
        }
      } else {
        try {
          labels = await recognizer.recognize(
            shot.path,
            settings: settings,
          );
          status = labels.isEmpty
              ? '未标出单词。登录后可用云端精修。'
              : '端上快标 ${labels.length} 个词；登录后识别更准';
        } catch (error) {
          status = '端上识词失败，请检查相机权限后重试';
          _toast('识词失败：${error.toString()}');
        }
      }

      if (!mounted) return;
      setState(() {
        _labels = labels;
        _saved
          ..clear()
          ..addAll(labels.take(3).map((SceneWordLabel l) => l.word));
        if (labels.isNotEmpty) {
          _freeUsed = (_freeUsed + 1).clamp(0, _freeQuota);
        }
        _status = status;
        _busy = false;
      });
      for (final SceneWordLabel label in labels.take(3)) {
        _collectPhotoWordQuiet(label);
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _status = '';
        });
        _toast('无法打开相机/相册，请检查权限后重试');
      }
    }
  }

  Future<void> _startEtymology() async {
    final List<String> words = (_saved.isNotEmpty
            ? _saved.toList(growable: false)
            : _labels
                .map((SceneWordLabel l) => l.word)
                .where((String w) => w.trim().isNotEmpty)
                .take(8)
                .toList(growable: false))
        .map((String w) => w.trim())
        .where((String w) => w.isNotEmpty)
        .toList(growable: false);
    final List<String> focus =
        words.isEmpty ? <String>['library'] : words;
    final String joined = focus.join(', ');
    final String materialId = focus.join('+');
    final CoachExplainStyle style = ref.read(coachExplainStyleProvider);
    final String extra = style.speaksChinese
        ? '拍照识物词精讲，保留词：$joined。请覆盖全部保留词（不要只讲其中一个），'
            '结合眼前场景讲词根/用法，并各给一句可跟读例句。'
            '讲解风格：中教·中英夹杂。开场钩子可用「从这棵树说起」一类短句。'
        : 'Photo vocabulary lesson. Retained words: $joined. '
            'Cover EVERY retained word (do not teach only one). '
            'Explain roots/usage from the scene and give one shadowable '
            'English example per word. Teacher style: pure foreign teacher — '
            'English-only narration, board, and prompts (no Chinese). '
            'Short English hook titles only.';
    await showGuidedLessonLayer(
      context,
      materialType: 'word',
      materialId: materialId,
      words: focus,
      extraContext: extra,
    );
  }

  @override
  Widget build(BuildContext context) {
    final LearningSettingsState settings =
        ref.watch(learningSettingsProvider);
    final DigitalHumanPersona persona = settings.selectedDigitalHuman;
    final CoachExplainStyle style = ref.watch(coachExplainStyleProvider);
    final String personaName =
        tutorPersonaDisplayName(persona.id, persona.displayName);
    final bool hasWords = _labels.isNotEmpty;
    final bool useCartoon =
        settings.cartoonDigitalHuman && persona.hasCartoonAtlas;
    final Widget teacherFace = useCartoon
        ? ColoredBox(
            color: const Color(0xFF18122A),
            child: CartoonCoachSprite(
              asset: persona.cartoonAssetPath,
              motion: _busy ? CoachMotion.thinking : CoachMotion.idle,
              mouth: CoachViseme.closed,
              phase: 0,
            ),
          )
        : Image.asset(
            persona.assetPath,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => ColoredBox(
              color: CompanionCourseTokens.pill,
              child: Icon(
                Icons.face_retouching_natural_rounded,
                color: CompanionCourseTokens.cyan.withValues(alpha: 0.9),
                size: 36,
              ),
            ),
          );

    return PadScaffold(
      currentDestination: AppNavDestination.aiTutor,
      showContinueLearning: false,
      backgroundColor: const Color(0xFF1A1240),
      body: CompanionScenicShell(
        showBottomBrand: false,
        topBar: Padding(
          padding: const EdgeInsets.fromLTRB(8, 2, 12, 0),
          child: Row(
            children: <Widget>[
              IconButton(
                onPressed: () {
                  if (context.canPop()) {
                    context.pop();
                  } else {
                    context.go('/ai-tutor');
                  }
                },
                icon: const Icon(
                  Icons.arrow_back_ios_new_rounded,
                  size: 18,
                  color: CompanionCourseTokens.text,
                ),
              ),
              const CompanionTopLogoBadge(),
              const Spacer(),
              Text(
                '今日 $_freeUsed/$_freeQuota',
                style: const TextStyle(
                  color: CompanionCourseTokens.muted,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
        // Dense single-screen lobby: DH + photo + chips + sticky CTA.
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 2, 14, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Center(
                child: CompanionCircularStage(
                  diameter: 72,
                  captionGap: 3,
                  ringWidth: 2.5,
                  caption: hasWords
                      ? '老师准备好了'
                      : (useCartoon
                          ? '$personaName · 数字人'
                          : '$personaName · 伴学老师'),
                  child: teacherFace,
                ),
              ),
              const SizedBox(height: 6),
              Expanded(
                child: CompanionGlassCard(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                  radius: 16,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          const Text(
                            '互动识词课',
                            style: TextStyle(
                              color: CompanionCourseTokens.text,
                              fontSize: 17,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          const Spacer(),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: CompanionCourseTokens.pill,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: CompanionCourseTokens.cyan
                                    .withValues(alpha: 0.4),
                              ),
                            ),
                            child: const Text(
                              '认物 → 精讲 → 跟读',
                              style: TextStyle(
                                color: CompanionCourseTokens.cyan,
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Expanded(
                        child: _PhotoStage(
                          imagePath: _imagePath,
                          labels: _labels,
                          saved: _saved,
                          busy: _busy,
                          isInWordbook: _isInWordbook,
                          onToggle: _toggleRetainWord,
                          onCamera: () => unawaited(_pick(ImageSource.camera)),
                          onGallery: () =>
                              unawaited(_pick(ImageSource.gallery)),
                          fill: true,
                        ),
                      ),
                      if (_status.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 6),
                        Text(
                          _status,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: CompanionCourseTokens.muted,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                      if (hasWords) ...<Widget>[
                        const SizedBox(height: 8),
                        Text(
                          '点词收藏 ★ 后开课',
                          style: TextStyle(
                            color: CompanionCourseTokens.muted
                                .withValues(alpha: 0.95),
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 6),
                        SizedBox(
                          height: 34,
                          child: ListView(
                            scrollDirection: Axis.horizontal,
                            children: <Widget>[
                              for (final SceneWordLabel label in _labels)
                                Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: _WordCollectChip(
                                    word: label.word,
                                    selected: _saved.contains(label.word) ||
                                        _isInWordbook(label.word),
                                    onTap: () => _toggleRetainWord(label),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: _TeacherStylePill(
                                label: '中教',
                                selected:
                                    style == CoachExplainStyle.zhTeacher,
                                onTap: () => unawaited(
                                  ref
                                      .read(
                                        coachExplainStyleProvider.notifier,
                                      )
                                      .setStyle(CoachExplainStyle.zhTeacher),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _TeacherStylePill(
                                label: '外教',
                                selected:
                                    style == CoachExplainStyle.enTeacher,
                                onTap: () => unawaited(
                                  ref
                                      .read(
                                        coachExplainStyleProvider.notifier,
                                      )
                                      .setStyle(CoachExplainStyle.enTeacher),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ] else ...<Widget>[
                        const SizedBox(height: 8),
                        Text(
                          '拍桌面 / 文具 / 路牌，老师带你认物精讲',
                          style: TextStyle(
                            color: CompanionCourseTokens.muted
                                .withValues(alpha: 0.95),
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (hasWords) ...<Widget>[
                const SizedBox(height: 8),
                CompanionLimeButton(
                  label: '★ 开始互动课',
                  dense: true,
                  onPressed:
                      _busy ? null : () => unawaited(_startEtymology()),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _PhotoStage extends StatelessWidget {
  const _PhotoStage({
    required this.imagePath,
    required this.labels,
    required this.saved,
    required this.busy,
    required this.isInWordbook,
    required this.onToggle,
    required this.onCamera,
    required this.onGallery,
    this.fill = false,
  });

  final String? imagePath;
  final List<SceneWordLabel> labels;
  final Set<String> saved;
  final bool busy;
  final bool Function(String word) isInWordbook;
  final void Function(SceneWordLabel label) onToggle;
  final VoidCallback onCamera;
  final VoidCallback onGallery;
  final bool fill;

  @override
  Widget build(BuildContext context) {
    final Widget stage = ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Material(
        color: CompanionCourseTokens.pill,
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
              final Size canvas = Size(
                constraints.maxWidth,
                constraints.maxHeight,
              );
              final List<PlacedSceneWordLabel> placed =
                  imagePath != null && labels.isNotEmpty
                      ? layoutSceneWordLabels(
                          labels: labels,
                          canvasSize: canvas,
                          measure: _measurePhotoChatChip,
                          gap: 6,
                          padding: const EdgeInsetsLike(8, 8, 8, 56),
                        )
                      : const <PlacedSceneWordLabel>[];
              return Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  if (imagePath != null)
                    Image.file(File(imagePath!), fit: BoxFit.cover)
                  else
                    InkWell(
                      onTap: busy ? null : onCamera,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          Container(
                            width: 72,
                            height: 72,
                            decoration: BoxDecoration(
                              color: CompanionCourseTokens.cardSolid,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: CompanionCourseTokens.cyan,
                                width: 1.5,
                              ),
                            ),
                            child: const Icon(
                              Icons.photo_camera_outlined,
                              size: 32,
                              color: CompanionCourseTokens.text,
                            ),
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            '点击拍照认物',
                            style: TextStyle(
                              color: CompanionCourseTokens.text,
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            '拍桌面 / 文具 / 路牌开始识词',
                            style: TextStyle(
                              color: CompanionCourseTokens.muted,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 14),
                          OutlinedButton(
                            onPressed: busy ? null : onGallery,
                            style: OutlinedButton.styleFrom(
                              foregroundColor: CompanionCourseTokens.cyan,
                              side: const BorderSide(
                                color: CompanionCourseTokens.cyan,
                                width: 1.2,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(18),
                              ),
                            ),
                            child: const Text(
                              '从相册导入',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (placed.isNotEmpty)
                    CustomPaint(
                      painter: _SceneLabelLeaderPainter(
                        placed: placed,
                        color: CompanionCourseTokens.cyan.withValues(alpha: 0.7),
                      ),
                    ),
                  for (final PlacedSceneWordLabel item in placed)
                    Positioned(
                      left: item.rect.left,
                      top: item.rect.top,
                      width: item.rect.width,
                      height: item.rect.height,
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          onTap: busy ? null : () => onToggle(item.label),
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            alignment: Alignment.center,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: CompanionCourseTokens.cyan.withValues(
                                alpha: saved.contains(item.label.word)
                                    ? 0.95
                                    : 0.78,
                              ),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: saved.contains(item.label.word)
                                    ? CompanionCourseTokens.star
                                    : CompanionCourseTokens.cyan,
                                width: saved.contains(item.label.word) ? 1.6 : 1.2,
                              ),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Flexible(
                                  child: Text(
                                    item.label.chinese.isEmpty
                                        ? item.label.word
                                        : '${item.label.word} · ${item.label.chinese}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: Color(0xFF102018),
                                      fontWeight: FontWeight.w800,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Icon(
                                  (saved.contains(item.label.word) ||
                                          isInWordbook(item.label.word))
                                      ? Icons.star_rounded
                                      : Icons.star_border_rounded,
                                  size: 14,
                                  color: const Color(0xFF102018),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (imagePath != null)
                    Positioned(
                      left: 10,
                      right: 10,
                      bottom: 10,
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: OutlinedButton(
                              onPressed: busy ? null : onCamera,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: CompanionCourseTokens.text,
                                backgroundColor: Colors.black.withValues(
                                  alpha: 0.45,
                                ),
                                side: BorderSide(
                                  color: CompanionCourseTokens.text
                                      .withValues(alpha: 0.7),
                                ),
                                padding:
                                    const EdgeInsets.symmetric(vertical: 10),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              child: const Text(
                                '重新拍照',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: OutlinedButton(
                              onPressed: busy ? null : onGallery,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: CompanionCourseTokens.cyan,
                                backgroundColor: Colors.black.withValues(
                                  alpha: 0.45,
                                ),
                                side: const BorderSide(
                                  color: CompanionCourseTokens.cyan,
                                  width: 1.2,
                                ),
                                padding:
                                    const EdgeInsets.symmetric(vertical: 10),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              child: const Text(
                                '从相册导入',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (busy)
                    ColoredBox(
                      color: Colors.black.withValues(alpha: 0.35),
                      child: const Center(
                        child: CircularProgressIndicator(
                          color: CompanionCourseTokens.cyan,
                        ),
                      ),
                    ),
                ],
              );
          },
        ),
      ),
    );
    if (fill) {
      return SizedBox.expand(child: stage);
    }
    return AspectRatio(aspectRatio: 4 / 3, child: stage);
  }
}

class _WordCollectChip extends StatelessWidget {
  const _WordCollectChip({
    required this.word,
    required this.selected,
    required this.onTap,
  });

  final String word;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: selected
                ? CompanionCourseTokens.pill
                : CompanionCourseTokens.cardSolid,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected
                  ? CompanionCourseTokens.star
                  : CompanionCourseTokens.text.withValues(alpha: 0.55),
              width: selected ? 1.5 : 1,
              strokeAlign: BorderSide.strokeAlignInside,
            ),
          ),
          child: Text(
            selected ? '$word ★' : word,
            style: TextStyle(
              color: selected
                  ? CompanionCourseTokens.star
                  : CompanionCourseTokens.text,
              fontWeight: FontWeight.w800,
              fontSize: 13,
            ),
          ),
        ),
      ),
    );
  }
}

class _TeacherStylePill extends StatelessWidget {
  const _TeacherStylePill({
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
      color: selected
          ? CompanionCourseTokens.lavender.withValues(alpha: 0.85)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected
                  ? CompanionCourseTokens.lavender
                  : CompanionCourseTokens.text.withValues(alpha: 0.45),
            ),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: selected
                  ? const Color(0xFF1A1230)
                  : CompanionCourseTokens.text,
              fontWeight: FontWeight.w800,
              fontSize: 12,
            ),
          ),
        ),
      ),
    );
  }
}

Size _measurePhotoChatChip(SceneWordLabel label) {
  final String text = label.chinese.isEmpty
      ? label.word
      : '${label.word} · ${label.chinese}';
  final TextPainter painter = TextPainter(
    text: TextSpan(
      text: text,
      style: const TextStyle(
        fontWeight: FontWeight.w800,
        fontSize: 12,
      ),
    ),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout(maxWidth: 220);
  return Size(
    (painter.width + 20).clamp(48, 220),
    (painter.height + 10).clamp(24, 36),
  );
}

class _SceneLabelLeaderPainter extends CustomPainter {
  const _SceneLabelLeaderPainter({
    required this.placed,
    required this.color,
  });

  final List<PlacedSceneWordLabel> placed;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;
    final Paint dot = Paint()..color = color;
    for (final PlacedSceneWordLabel item in placed) {
      if (!item.needsLeader) continue;
      final Offset tip = _nearestPointOnRect(item.rect, item.anchor);
      canvas.drawLine(item.anchor, tip, paint);
      canvas.drawCircle(item.anchor, 2.4, dot);
    }
  }

  Offset _nearestPointOnRect(Rect rect, Offset point) {
    final double x = point.dx.clamp(rect.left, rect.right);
    final double y = point.dy.clamp(rect.top, rect.bottom);
    if (x > rect.left && x < rect.right && y > rect.top && y < rect.bottom) {
      return rect.center;
    }
    return Offset(x, y);
  }

  @override
  bool shouldRepaint(covariant _SceneLabelLeaderPainter oldDelegate) {
    return oldDelegate.placed != placed || oldDelegate.color != color;
  }
}
