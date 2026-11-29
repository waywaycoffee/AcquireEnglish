import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../digital_human/data/digital_human_catalog.dart';
import '../../digital_human/data/scene_word_recognizer.dart';
import '../../digital_human/domain/coach_explain_style.dart';
import '../../digital_human/domain/scene_word_label.dart';
import '../../digital_human/presentation/coach_explain_style_provider.dart';
import '../../digital_human/presentation/guided_lesson_layer.dart';
import '../../navigation/presentation/navigation_destination.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../domain/tutor_focus_material.dart';

/// 拍照识词 under tutor IA (Pencil confirm-ai-tutor-photo-chat).
/// Same persona / explain style as 导师 · 数字人 — not a free-chat side door.
class AiTutorPhotoChatScreen extends ConsumerStatefulWidget {
  const AiTutorPhotoChatScreen({super.key});

  @override
  ConsumerState<AiTutorPhotoChatScreen> createState() =>
      _AiTutorPhotoChatScreenState();
}

class _AiTutorPhotoChatScreenState
    extends ConsumerState<AiTutorPhotoChatScreen> {
  static const List<SceneWordLabel> _demoLabels = <SceneWordLabel>[
    SceneWordLabel(
      word: 'notebook',
      chinese: '笔记本',
      anchorX: 0.28,
      anchorY: 0.42,
    ),
    SceneWordLabel(
      word: 'cup',
      chinese: '杯子',
      anchorX: 0.72,
      anchorY: 0.38,
    ),
    SceneWordLabel(
      word: 'pen',
      chinese: '笔',
      anchorX: 0.48,
      anchorY: 0.62,
    ),
  ];

  String? _imagePath;
  List<SceneWordLabel> _labels = _demoLabels;
  final Set<String> _saved = <String>{'cup', 'notebook', 'pen'};
  bool _busy = false;
  int _freeUsed = 1;
  static const int _freeQuota = 3;

  Future<void> _pick(ImageSource source) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final XFile? shot = await ImagePicker().pickImage(
        source: source,
        maxWidth: 1600,
        imageQuality: 88,
      );
      if (shot == null) {
        if (mounted) setState(() => _busy = false);
        return;
      }
      List<SceneWordLabel> labels = _demoLabels;
      try {
        labels = await ref.read(sceneWordRecognizerProvider).recognize(
              shot.path,
              settings: ref.read(learningSettingsProvider),
            );
        if (labels.isEmpty) labels = _demoLabels;
      } catch (_) {
        labels = _demoLabels;
      }
      if (!mounted) return;
      setState(() {
        _imagePath = shot.path;
        _labels = labels;
        _saved
          ..clear()
          ..addAll(labels.take(3).map((SceneWordLabel l) => l.word));
        _freeUsed = (_freeUsed + 1).clamp(1, _freeQuota);
        _busy = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('无法打开相机/相册，请检查权限后重试'),
            backgroundColor: AppDesignTokens.appWhite,
          ),
        );
      }
    }
  }

  Future<void> _startEtymology() async {
    final String word =
        _saved.isNotEmpty ? _saved.first : (_labels.isNotEmpty ? _labels.first.word : 'library');
    await showGuidedLessonLayer(
      context,
      materialType: 'word',
      materialId: word,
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
                  borderRadius: BorderRadius.circular(16),
                  child: Stack(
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
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: <Widget>[
                              Icon(
                                Icons.photo_camera_outlined,
                                size: 48,
                                color: AppDesignTokens.textSecondary,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                '拍桌面/文具开始认物',
                                style: TextStyle(
                                  color: AppDesignTokens.textSecondary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      for (final SceneWordLabel label in _labels)
                        Positioned(
                          left: (label.anchorX.clamp(0.08, 0.85)) *
                              MediaQuery.sizeOf(context).width *
                              0.55,
                          top: (label.anchorY.clamp(0.1, 0.8)) * 180,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: AppDesignTokens.navAccent
                                  .withValues(alpha: 0.88),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: AppDesignTokens.navAccent,
                                width: 1.2,
                              ),
                            ),
                            child: Text(
                              label.word,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ),
                    ],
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
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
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
                      '已保留的词',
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
                            label: Text(word),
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
                    borderRadius: BorderRadius.circular(14),
                    child: Image.asset(
                      persona.assetPath,
                      width: 96,
                      height: 112,
                      fit: BoxFit.cover,
                      errorBuilder: (BuildContext context, Object error,
                          StackTrace? st) {
                        return Container(
                          width: 96,
                          height: 112,
                          color: AppDesignTokens.navAccentSoft,
                          child: Icon(
                            Icons.person,
                            color: AppDesignTokens.navAccent,
                            size: 36,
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
                  '让数字人开始词根讲解',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                ),
              ),
              const SizedBox(height: 8),
              Center(
                child: TextButton(
                  onPressed: _busy
                      ? null
                      : () => unawaited(_pick(ImageSource.gallery)),
                  child: Text(
                    '相册导入',
                    style: TextStyle(
                      color: AppDesignTokens.navAccent,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
              Center(
                child: TextButton.icon(
                  onPressed: _busy
                      ? null
                      : () => unawaited(_pick(ImageSource.camera)),
                  icon: Icon(
                    Icons.photo_camera_outlined,
                    size: 18,
                    color: AppDesignTokens.textSecondary,
                  ),
                  label: Text(
                    '拍照认物',
                    style: TextStyle(
                      color: AppDesignTokens.textSecondary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '讲完回归今日复习 · 拍照一行；属于导师辅导，不另开自由陪聊',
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
