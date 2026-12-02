import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../authentication/presentation/auth_session.dart';
import '../../digital_human/data/digital_human_catalog.dart';
import '../../digital_human/data/scene_word_recognizer.dart';
import '../../digital_human/domain/coach_explain_style.dart';
import '../../digital_human/domain/scene_word_label.dart';
import '../../digital_human/domain/scene_word_label_layout.dart';
import '../../digital_human/presentation/coach_explain_style_provider.dart';
import '../../digital_human/presentation/guided_lesson_layer.dart';
import '../../navigation/presentation/navigation_destination.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../words/presentation/word_book_provider.dart';
import '../domain/tutor_focus_material.dart';

/// 拍照识词 under tutor IA (Pencil confirm-ai-tutor-photo-chat).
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
        backgroundColor: AppDesignTokens.appWhite,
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
          // Cloud failed — try on-device so the feature still works offline.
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
      // Pre-selected tags also go into the wordbook so 拍照词 are collectible.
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
    await showGuidedLessonLayer(
      context,
      materialType: 'word',
      materialId: materialId,
      words: focus,
      extraContext:
          '拍照识物词精讲，保留词：$joined。请覆盖全部保留词（不要只讲其中一个），'
          '结合眼前场景讲词根/用法，并各给一句可跟读例句。'
          '讲解风格：${style.speaksChinese ? '中教·中英夹杂' : '纯外教·English only'}。',
    );
  }

  @override
  Widget build(BuildContext context) {
    final DigitalHumanPersona persona =
        ref.watch(learningSettingsProvider).selectedDigitalHuman;
    final CoachExplainStyle style = ref.watch(coachExplainStyleProvider);
    final String personaName =
        tutorPersonaDisplayName(persona.id, persona.displayName);

    return PadScaffold(
      currentDestination: AppNavDestination.aiTutor,
      showContinueLearning: false,
      backgroundColor: AppDesignTokens.softWhite,
      body: ColoredBox(
        color: AppDesignTokens.softWhite,
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            children: <Widget>[
              Row(
                children: <Widget>[
                  IconButton(
                    onPressed: () {
                      if (context.canPop()) {
                        context.pop();
                      } else {
                        context.go('/ai-tutor');
                      }
                    },
                    icon: Icon(
                      Icons.arrow_back_ios_new_rounded,
                      size: 18,
                      color: AppDesignTokens.textPrimary,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      '拍照识词',
                      style: TextStyle(
                        color: AppDesignTokens.textPrimary,
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  ClipOval(
                    child: Image.asset(
                      persona.assetPath,
                      width: 32,
                      height: 32,
                      fit: BoxFit.cover,
                      errorBuilder: (BuildContext context, Object error,
                          StackTrace? st) {
                        return CircleAvatar(
                          radius: 16,
                          backgroundColor: AppDesignTokens.navAccentSoft,
                          child: Icon(
                            Icons.person,
                            size: 16,
                            color: AppDesignTokens.navAccent,
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '$personaName将讲解',
                    style: TextStyle(
                      color: AppDesignTokens.textSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '认物 → 词根精讲 → 跟读 → 回写今日复习',
                style: TextStyle(
                  color: AppDesignTokens.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 14),
              AspectRatio(
                aspectRatio: 4 / 3,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: Material(
                    color: AppDesignTokens.appWhite,
                    child: LayoutBuilder(
                      builder:
                          (BuildContext context, BoxConstraints constraints) {
                        final Size canvas = Size(
                          constraints.maxWidth,
                          constraints.maxHeight,
                        );
                        final List<PlacedSceneWordLabel> placed =
                            _imagePath != null && _labels.isNotEmpty
                                ? layoutSceneWordLabels(
                                    labels: _labels,
                                    canvasSize: canvas,
                                    measure: _measurePhotoChatChip,
                                    gap: 6,
                                    padding: const EdgeInsetsLike(
                                      8,
                                      8,
                                      8,
                                      56,
                                    ),
                                  )
                                : const <PlacedSceneWordLabel>[];
                        return Stack(
                      fit: StackFit.expand,
                      children: <Widget>[
                        if (_imagePath != null)
                          Image.file(
                            File(_imagePath!),
                            fit: BoxFit.cover,
                          )
                        else
                          ColoredBox(
                            color: AppDesignTokens.softGray,
                            child: Column(
                              children: <Widget>[
                                Expanded(
                                  child: InkWell(
                                    onTap: _busy
                                        ? null
                                        : () => unawaited(
                                              _pick(ImageSource.camera),
                                            ),
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: <Widget>[
                                        Container(
                                          width: 72,
                                          height: 72,
                                          decoration: BoxDecoration(
                                            color: AppDesignTokens.appWhite,
                                            shape: BoxShape.circle,
                                            border: Border.all(
                                              color: AppDesignTokens.navAccent,
                                              width: 1.5,
                                            ),
                                          ),
                                          child: Icon(
                                            Icons.photo_camera_outlined,
                                            size: 32,
                                            color:
                                                AppDesignTokens.textPrimary,
                                          ),
                                        ),
                                        const SizedBox(height: 12),
                                        Text(
                                          '点击拍照认物',
                                          style: TextStyle(
                                            color:
                                                AppDesignTokens.textPrimary,
                                            fontSize: 17,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          '拍桌面 / 文具 / 路牌开始识词',
                                          style: TextStyle(
                                            color: AppDesignTokens
                                                .textSecondary,
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 20),
                                  child: OutlinedButton(
                                    onPressed: _busy
                                        ? null
                                        : () => unawaited(
                                              _pick(ImageSource.gallery),
                                            ),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor:
                                          AppDesignTokens.navAccent,
                                      side: BorderSide(
                                        color: AppDesignTokens.navAccent,
                                        width: 1.2,
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 22,
                                        vertical: 10,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius:
                                            BorderRadius.circular(18),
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
                        if (placed.isNotEmpty)
                          CustomPaint(
                            painter: _SceneLabelLeaderPainter(
                              placed: placed,
                              color: AppDesignTokens.navAccent
                                  .withValues(alpha: 0.7),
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
                                onTap: _busy
                                    ? null
                                    : () => _toggleRetainWord(item.label),
                                borderRadius: BorderRadius.circular(12),
                                child: Container(
                                  alignment: Alignment.center,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppDesignTokens.navAccent
                                        .withValues(
                                      alpha: _saved.contains(item.label.word)
                                          ? 0.95
                                          : 0.82,
                                    ),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: _saved.contains(item.label.word)
                                          ? AppDesignTokens.onAccent
                                          : AppDesignTokens.navAccent,
                                      width: _saved.contains(item.label.word)
                                          ? 1.6
                                          : 1.2,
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
                                          style: TextStyle(
                                            color: AppDesignTokens.onAccent,
                                            fontWeight: FontWeight.w800,
                                            fontSize: 12,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      Icon(
                                        (_saved.contains(item.label.word) ||
                                                _isInWordbook(item.label.word))
                                            ? Icons.star_rounded
                                            : Icons.star_border_rounded,
                                        size: 14,
                                        color: AppDesignTokens.onAccent,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        if (_imagePath != null)
                          Positioned(
                            left: 12,
                            right: 12,
                            bottom: 12,
                            child: Row(
                              children: <Widget>[
                                Expanded(
                                  child: OutlinedButton(
                                    onPressed: _busy
                                        ? null
                                        : () => unawaited(
                                              _pick(ImageSource.camera),
                                            ),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor:
                                          AppDesignTokens.textPrimary,
                                      backgroundColor: AppDesignTokens.softWhite
                                          .withValues(alpha: 0.8),
                                      side: BorderSide(
                                        color: AppDesignTokens.textPrimary,
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 10,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius:
                                            BorderRadius.circular(12),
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
                                const SizedBox(width: 12),
                                Expanded(
                                  child: OutlinedButton(
                                    onPressed: _busy
                                        ? null
                                        : () => unawaited(
                                              _pick(ImageSource.gallery),
                                            ),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor:
                                          AppDesignTokens.navAccent,
                                      backgroundColor: AppDesignTokens.softWhite
                                          .withValues(alpha: 0.8),
                                      side: BorderSide(
                                        color: AppDesignTokens.navAccent,
                                        width: 1.2,
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 10,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius:
                                            BorderRadius.circular(12),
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
                        if (_busy)
                          ColoredBox(
                            color: Colors.black.withValues(alpha: 0.35),
                            child: const Center(
                              child: CircularProgressIndicator(),
                            ),
                          ),
                      ],
                        );
                      },
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: AppDesignTokens.navAccent,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    '今日免费 $_freeUsed/$_freeQuota 次',
                    style: TextStyle(
                      color: AppDesignTokens.onAccent,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              if (_status.isNotEmpty) ...<Widget>[
                const SizedBox(height: 8),
                Text(
                  _status,
                  style: TextStyle(
                    color: AppDesignTokens.textSecondary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    height: 1.35,
                  ),
                ),
              ],
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppDesignTokens.appWhite,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppDesignTokens.borderGray),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '已保留 / 收藏的词',
                      style: TextStyle(
                        color: AppDesignTokens.textPrimary,
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: <Widget>[
                        for (final String word in _saved)
                          InputChip(
                            avatar: Icon(
                              _isInWordbook(word)
                                  ? Icons.star_rounded
                                  : Icons.star_border_rounded,
                              size: 16,
                              color: AppDesignTokens.orange,
                            ),
                            label: Text(word),
                            onPressed: () {
                              SceneWordLabel? match;
                              for (final SceneWordLabel l in _labels) {
                                if (l.word == word) {
                                  match = l;
                                  break;
                                }
                              }
                              if (match != null) {
                                _collectPhotoWord(match);
                              }
                            },
                            onDeleted: () {
                              setState(() => _saved.remove(word));
                            },
                            backgroundColor: AppDesignTokens.softGray,
                            deleteIconColor: AppDesignTokens.textSecondary,
                            labelStyle: TextStyle(
                              color: AppDesignTokens.textPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                            side: BorderSide(color: AppDesignTokens.borderGray),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Text(
                '口语实战',
                style: TextStyle(
                  color: AppDesignTokens.textPrimary,
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.asset(
                      persona.assetPath,
                      width: 64,
                      height: 76,
                      fit: BoxFit.cover,
                      errorBuilder: (BuildContext context, Object error,
                          StackTrace? st) {
                        return Container(
                          width: 64,
                          height: 76,
                          color: AppDesignTokens.navAccentSoft,
                          child: Icon(
                            Icons.person,
                            color: AppDesignTokens.navAccent,
                            size: 28,
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      children: <Widget>[
                        _StyleCard(
                          title: '中文老师',
                          subtitle: '中英夹着讲词根',
                          selected: style == CoachExplainStyle.zhTeacher,
                          onTap: () => unawaited(
                            ref
                                .read(coachExplainStyleProvider.notifier)
                                .setStyle(CoachExplainStyle.zhTeacher),
                          ),
                        ),
                        const SizedBox(height: 8),
                        _StyleCard(
                          title: '纯外教',
                          subtitle: 'English only',
                          selected: style == CoachExplainStyle.enTeacher,
                          onTap: () => unawaited(
                            ref
                                .read(coachExplainStyleProvider.notifier)
                                .setStyle(CoachExplainStyle.enTeacher),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              FilledButton(
                onPressed: _busy ? null : () => unawaited(_startEtymology()),
                style: FilledButton.styleFrom(
                  backgroundColor: AppDesignTokens.navAccent,
                  foregroundColor: AppDesignTokens.onAccent,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: const Text(
                  '开始词根讲解',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                '讲完回归今日复习 · 拍照与相册都在上方相机区',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppDesignTokens.textSecondary,
                  fontSize: 11,
                  height: 1.35,
                ),
              ),
            ],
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

class _StyleCard extends StatelessWidget {
  const _StyleCard({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppDesignTokens.navAccent : AppDesignTokens.appWhite,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected
                  ? AppDesignTokens.navAccent
                  : AppDesignTokens.navAccent.withValues(alpha: 0.55),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                title,
                style: TextStyle(
                  color: selected
                      ? AppDesignTokens.onAccent
                      : AppDesignTokens.textPrimary,
                  fontWeight: FontWeight.w800,
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(
                  color: selected
                      ? AppDesignTokens.onAccent.withValues(alpha: 0.9)
                      : AppDesignTokens.textSecondary,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
